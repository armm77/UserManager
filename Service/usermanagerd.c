/*
   Project: UserManager
   Copyright (C) 2026 Andres Morales
   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

/* usermanagerd: runs as root and changes the accounts for the application.
 *
 * Who may ask: the members of the group "useradmin", and root. The kernel says
 * who is on the other side, and each connection has to give the password of that
 * same person before the first change.
 *
 * A request is "op NAME", then "FIELD VALUE" lines, and an empty line. The answer
 * is "ok" or "error CODE", perhaps more lines, and an empty line. The changes are
 * made by the tools of the system, never through a shell; the passwords go to
 * them by their standard input and are not logged.
 */
#ifdef __linux__
#define _GNU_SOURCE
#endif
#include <sys/types.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <pwd.h>
#include <security/pam_appl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <syslog.h>
#include <time.h>
#include <unistd.h>
#ifdef __linux__
#include <shadow.h>
#endif

#ifndef RUN_DIR
#ifdef __linux__
#define RUN_DIR "/run"
#else
#define RUN_DIR "/var/run"
#endif
#endif
#define SOCKET_PATH RUN_DIR "/usermanager.sock"
#define LOCK_PATH RUN_DIR "/usermanager.lock"
#ifndef PW
#define PW "/usr/sbin/pw"
#endif
#define MANAGERS "useradmin"
#define MAX_REQUEST 8192
#define MAX_FIELDS 12
#define MAX_CLIENTS 16
#define MAX_PER_USER 3
#define AUTH_SECONDS 300
#define MAX_NAMES 128

typedef struct { char login[33], home[PATH_MAX], gecos[512]; uid_t uid; gid_t gid; int locked, can_enter; } User;
typedef struct { char *key[MAX_FIELDS], *value[MAX_FIELDS]; int count; } Request;
typedef struct { int count; char name[MAX_NAMES][33]; } Names;

static int client = -1;
static User peer;
static char detail[1024];                       /* what a tool said when it failed */

/* ---- Answers ---- */

static void send_all(const char *s)
{
    size_t n = strlen(s);
    while (n > 0) {
        ssize_t w = write(client, s, n);
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) _exit(0);
        s += w;
        n -= (size_t)w;
    }
}

static void answer(const char *code)
{
    if (!code) { send_all("ok\n\n"); return; }
    send_all("error ");
    send_all(code);
    send_all("\n");
    if (!strcmp(code, "tool-failed") && *detail) { send_all(detail); send_all("\n"); }
    send_all("\n");
}

/* ---- Accounts ---- */

static void limits(unsigned long *first, unsigned long *last)
{
    *first = 1000;
    *last = 60000;
#ifdef __linux__
    FILE *f = fopen("/etc/login.defs", "re");
    char line[256];
    unsigned long v;
    while (f && fgets(line, sizeof line, f)) {
        if (sscanf(line, "UID_MIN %lu", &v) == 1 && v >= 500) *first = v;
        if (sscanf(line, "UID_MAX %lu", &v) == 1 && v > *first) *last = v;
    }
    if (f) fclose(f);
#endif
}

static int is_person(unsigned long id)
{
    unsigned long first, last;
    limits(&first, &last);
    return id >= first && id <= last;
}

static int is_locked(const struct passwd *p)
{
#ifdef __linux__
    struct spwd *s = getspnam(p->pw_name);
    return s && s->sp_expire == 1;
#else
    return !strncmp(p->pw_passwd, "*LOCKED*", 8);
#endif
}

static int shell_enters(const char *shell)
{
    const char *name = strrchr(shell, '/');
    name = name ? name + 1 : shell;
    return strcmp(name, "nologin") && strcmp(name, "false");
}

static int copy_user(const struct passwd *p, User *u)
{
    memset(u, 0, sizeof *u);
    if (!p || strlen(p->pw_name) >= sizeof u->login || strlen(p->pw_dir) >= sizeof u->home) return -1;
    strcpy(u->login, p->pw_name);
    strcpy(u->home, p->pw_dir);
    snprintf(u->gecos, sizeof u->gecos, "%s", p->pw_gecos ? p->pw_gecos : "");
    u->uid = p->pw_uid;
    u->gid = p->pw_gid;
    u->can_enter = shell_enters(p->pw_shell);
    u->locked = is_locked(p);
    return 0;
}

static int in_group(const char *login, const char *name)
{
    struct passwd *p = getpwnam(login);
    gid_t gid = p ? p->pw_gid : (gid_t)-1;
    struct group *g = getgrnam(name);
    if (!g) return 0;
    if (p && g->gr_gid == gid) return 1;
    for (char **m = g->gr_mem; m && *m; m++) if (!strcmp(*m, login)) return 1;
    return 0;
}

/* The group whose members administer the computer. */
static const char *admin_group(void)
{
#ifdef __linux__
    if (getgrnam("sudo")) return "sudo";
#endif
    return "wheel";
}

/* Whether someone else, a person who can log in, is in that group. */
static int others_in(const char *group, const char *login)
{
    static User all[512];
    int n = 0, found = 0;
    struct passwd *p;
    setpwent();
    while ((p = getpwent()) && n < 512)
        if (is_person(p->pw_uid) && strcmp(p->pw_name, login) && !copy_user(p, &all[n])) n++;
    endpwent();
    for (int i = 0; i < n && !found; i++) found = !all[i].locked && all[i].can_enter && in_group(all[i].login, group);
    return found;
}

/* The groups that name the user as a member, apart from the main one. */
static void groups_of(const char *login, Names *names)
{
    struct group *g;
    names->count = 0;
    setgrent();
    while ((g = getgrent()))
        for (char **m = g->gr_mem; m && *m; m++)
            if (!strcmp(*m, login) && names->count < MAX_NAMES && strlen(g->gr_name) < 33) {
                strcpy(names->name[names->count++], g->gr_name);
                break;
            }
    endgrent();
}

static int has(const Names *names, const char *name)
{
    for (int i = 0; i < names->count; i++) if (!strcmp(names->name[i], name)) return 1;
    return 0;
}

/* ---- Checks of what is asked ---- */

static int good_login(const char *s)
{
    size_t n = strlen(s);
    if (n < 1 || n > 32 || !((s[0] >= 'a' && s[0] <= 'z') || s[0] == '_')) return 0;
    return strspn(s, "abcdefghijklmnopqrstuvwxyz0123456789_-") == n;
}

/* UTF-8, without the characters that separate the fields of the files. */
static int good_name(const char *s)
{
    const unsigned char *p = (const unsigned char *)s;
    size_t n = strlen(s);
    if (n < 1 || n > 128) return 0;
    while (*p) {
        int more = *p < 0x80 ? 0 : (*p >= 0xc2 && *p < 0xe0) ? 1 : (*p & 0xf0) == 0xe0 ? 2 : (*p >= 0xf0 && *p < 0xf5) ? 3 : -1;
        if (more < 0 || *p < 0x20 || *p == 0x7f || strchr(":,&\\=\"", *p)) return 0;
        if (*p == 0xc2 && p[1] < 0xa0) return 0;
        for (p++; more > 0; more--, p++) if ((*p & 0xc0) != 0x80) return 0;
    }
    return 1;
}

static int good_password(const char *s)
{
    size_t n = strlen(s);
    if (n < 8 || n > 128) return 0;
    for (; *s; s++) if ((unsigned char)*s < 0x20 || *s == 0x7f) return 0;
    return 1;
}

static int good_shell(const char *s)
{
    int found = 0;
    char *one;
    if (access(s, X_OK)) return 0;
    setusershell();
    while (!found && (one = getusershell())) found = !strcmp(one, s);
    endusershell();
    return found;
}

/* "a,b,c", groups that exist. */
static const char *read_groups(const char *text, Names *names)
{
    char copy[MAX_REQUEST], *rest = copy, *one;
    names->count = 0;
    snprintf(copy, sizeof copy, "%s", text);
    while ((one = strsep(&rest, ","))) {
        if (!*one) continue;
        if (strlen(one) > 32 || names->count == MAX_NAMES) return "bad-request";
        if (one[0] == '-' || !getgrnam(one)) return "no-such-group";
        if (!has(names, one)) strcpy(names->name[names->count++], one);
    }
    return NULL;
}

/* ---- Tools ---- */

/* Runs a program with that text in its input. Returns NULL or "tool-failed". */
static const char *run(const char *input, const char *const argv[])
{
    static char *const clean[] = { "PATH=/usr/sbin:/usr/bin:/sbin:/bin", "LC_ALL=C", NULL };
    int in[2], out[2], status = -1;
    size_t n = 0;
    ssize_t r;
    pid_t pid;
    *detail = 0;
    if (pipe(in)) return "tool-failed";
    if (pipe(out)) { close(in[0]); close(in[1]); return "tool-failed"; }
    if ((pid = fork()) == 0) {
        dup2(in[0], 0);
        dup2(out[1], 1);
        dup2(out[1], 2);
        for (int fd = 3; fd < 64; fd++) close(fd);
        signal(SIGPIPE, SIG_DFL);
        signal(SIGCHLD, SIG_DFL);
        umask(022);
        execve(argv[0], (char *const *)argv, clean);
        _exit(127);
    }
    close(in[0]);
    close(out[1]);
    if (pid > 0 && input) {
        size_t left = strlen(input);
        while (left > 0 && (r = write(in[1], input, left)) > 0) { input += r; left -= (size_t)r; }
    }
    close(in[1]);
    if (pid > 0) {
        char part[256];
        while ((r = read(out[0], part, sizeof part)) > 0)
            for (ssize_t i = 0; i < r && n < sizeof detail - 1; i++) {
                unsigned char c = (unsigned char)part[i];
                detail[n++] = c == '\n' ? ' ' : c < 0x20 ? '?' : (char)c;
            }
        while (n > 0 && detail[n - 1] == ' ') n--;
        detail[n] = 0;
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR) ;
    }
    close(out[0]);
    if (pid > 0 && WIFEXITED(status) && WEXITSTATUS(status) == 0) return NULL;
    syslog(LOG_ERR, "%s failed: %s", argv[0], detail);
    return "tool-failed";
}
#define RUN(input, ...) run(input, (const char *const[]){ __VA_ARGS__, NULL })

static const char *set_password(const char *login, const char *password)
{
#ifdef __linux__
    char line[256];
    snprintf(line, sizeof line, "%s:%s\n", login, password);
    const char *bad = RUN(line, "/usr/sbin/chpasswd");
#else
    char line[256];
    snprintf(line, sizeof line, "%s\n", password);
    const char *bad = RUN(line, PW, "usermod", "-n", login, "-h", "0");
#endif
    explicit_bzero(line, sizeof line);
    return bad;
}

static const char *set_groups(const char *login, const Names *names)
{
    char list[MAX_NAMES * 34] = "";
    for (int i = 0; i < names->count; i++) {
        if (i) strcat(list, ",");
        strcat(list, names->name[i]);
    }
#ifdef __linux__
    return RUN(NULL, "/usr/sbin/usermod", "-G", list, "--", login);
#else
    return RUN(NULL, PW, "usermod", "-n", login, "-G", list);
#endif
}

static const char *set_enabled(const User *u, int enabled)
{
    if (enabled != u->locked) return NULL;      /* it already is */
#ifdef __linux__
    if (!enabled) return RUN(NULL, "/usr/sbin/usermod", "-L", "-e", "1", "--", u->login);
    const char *bad = RUN(NULL, "/usr/sbin/usermod", "-e", "", "--", u->login);
    struct spwd *s = getspnam(u->login);
    if (!bad && s && s->sp_pwdp[0] == '!' && s->sp_pwdp[1] == '$') bad = RUN(NULL, "/usr/sbin/usermod", "-U", "--", u->login);
    return bad;
#else
    return RUN(NULL, PW, enabled ? "unlock" : "lock", u->login);
#endif
}

/* ---- Home folders ---- */

/* Where the homes are: /Users in NEXTSPACE, or the place the system says. */
static void home_base(char *base, size_t size)
{
    struct stat st;
    snprintf(base, size, "/Users");
    if (!stat(base, &st) && S_ISDIR(st.st_mode)) return;
    snprintf(base, size, "/home");
#ifdef __linux__
    if (!RUN(NULL, "/usr/sbin/useradd", "-D")) {
        char *h = strstr(detail, "HOME=/");
        if (h && (h == detail || h[-1] == ' ')) snprintf(base, size, "%.*s", (int)strcspn(h + 5, " "), h + 5);
    }
#endif
}

/* Whether only root can change that folder and those above it. If not, someone could
 * put a link in the way while root works there. */
static int only_root_writes(const char *folder)
{
    static const char *const system[] = { "bin", "boot", "compat", "dev", "etc", "lib", "lib32", "lib64", "libexec",
        "proc", "rescue", "root", "run", "sbin", "sys", "tmp", "usr", "var", "Applications", "Developer", "Library" };
    char part[PATH_MAX], *p;
    struct stat st;
    snprintf(part, sizeof part, "%s", folder);
    if (strcmp(folder, "/usr/home") && strncmp(folder, "/usr/home/", 10) && strcmp(folder, "/var/home") && strncmp(folder, "/var/home/", 10)) {
        size_t n = strcspn(folder + 1, "/");
        for (size_t i = 0; i < sizeof system / sizeof *system; i++)
            if (strlen(system[i]) == n && !strncmp(system[i], folder + 1, n)) return 0;
    }
    for (p = part + 1; ; p++) {
        if (*p && *p != '/') continue;
        char c = *p;
        *p = 0;
        if (stat(part, &st) || !S_ISDIR(st.st_mode) || st.st_uid != 0 || (st.st_mode & 022)) return 0;
        if (!c) return 1;
        *p = c;
    }
}

/* The folder for a home, existing or not: inside another that exists. */
static int good_home(const char *path)
{
    char parent[PATH_MAX], real[PATH_MAX], *last;
    size_t n = strlen(path);
    if (n < 4 || n > 255 || path[0] != '/' || path[n - 1] == '/' || strstr(path, "//") || strstr(path, "/.")) return 0;
    if (strspn(path, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-/") != n) return 0;
    strcpy(parent, path);
    last = strrchr(parent, '/');
    if (last == parent || last[1] == '-') return 0;
    *last = 0;
    return only_root_writes(parent) && realpath(parent, real) && strcmp(real, "/") && only_root_writes(real);
}

static int is_busy(const User *u)
{
    char uid[24];
    snprintf(uid, sizeof uid, "%lu", (unsigned long)u->uid);
#ifdef __linux__
    return !RUN(NULL, "/usr/bin/pgrep", "-U", uid);
#else
    return !RUN(NULL, "/bin/pgrep", "-U", uid);
#endif
}

/* Whether the home, which exists, is a folder of that user and of nobody else, two
 * levels deep at least. */
static int home_is_own(const User *u)
{
    const char *second = strchr(u->home + 1, '/');
    struct passwd *p;
    struct stat st;
    size_t n = strlen(u->home);
    int shared = 0;
    if (u->home[0] != '/' || !second || !second[1] || strstr(u->home, "/..") || strstr(u->home, "//")) return 0;
    if (lstat(u->home, &st) || !S_ISDIR(st.st_mode) || st.st_uid != u->uid) return 0;
    setpwent();
    while ((p = getpwent()))
        if (p->pw_uid != u->uid && !strncmp(p->pw_dir, u->home, n) && (!p->pw_dir[n] || p->pw_dir[n] == '/')) shared = 1;
    endpwent();
    return !shared;
}

/* What prevents a user from having that home, before changing anything. */
static const char *may_have_home(const User *u, const char *home)
{
    struct stat st, above;
    char parent[PATH_MAX];
    if (!good_home(home)) return "bad-home";
    if (is_busy(u)) return "user-busy";
    /* A folder that is already his is used as it is, and the other stays. */
    if (!lstat(home, &st)) {
        User other = *u;
        strcpy(other.home, home);
        return home_is_own(&other) ? NULL : "home-exists";
    }
    if (lstat(u->home, &st)) return NULL;       /* there is nothing to move */
    if (!home_is_own(u)) return "home-unsafe";
    size_t n = strlen(u->home);
    if (!strncmp(home, u->home, n) && home[n] == '/') return "bad-home";
    strcpy(parent, u->home);
    *strrchr(parent, '/') = 0;
    if (stat(parent, &above) || above.st_dev != st.st_dev) return "home-mounted";
    return NULL;
}

/* Moves the files, or makes the folder if there was none, and then notes the change. */
static const char *set_home(const User *u, const char *home)
{
    const char *bad = NULL;
    struct stat st;
    int moved = 0;
    if (lstat(home, &st)) {
        if (!lstat(u->home, &st)) {
            if ((bad = RUN(NULL, "/bin/mv", "--", u->home, home))) return bad;
            moved = 1;
        } else if (mkdir(home, 0700) || lchown(home, u->uid, u->gid)) {
            snprintf(detail, sizeof detail, "%s: %s", home, strerror(errno));
            return "tool-failed";
        }
    }
#ifdef __linux__
    bad = RUN(NULL, "/usr/sbin/usermod", "-d", home, "--", u->login);
#else
    bad = RUN(NULL, PW, "usermod", "-n", u->login, "-d", home);
#endif
    if (bad && moved) {                         /* back to where the account says */
        char why[sizeof detail];
        memcpy(why, detail, sizeof why);
        RUN(NULL, "/bin/mv", "--", home, u->home);
        memcpy(detail, why, sizeof why);
    }
    return bad;
}

/* ---- Operations ---- */

static const char *field(const Request *r, const char *key)
{
    for (int i = 0; i < r->count; i++) if (!strcmp(r->key[i], key)) return r->value[i];
    return NULL;
}

/* The user of a request: a person, never an account of the system. */
static const char *find_user(const Request *r, User *u)
{
    const char *login = field(r, "login");
    if (!login) return "bad-request";
    struct passwd *p = getpwnam(login);
    if (!p || copy_user(p, u)) return "no-such-user";
    return is_person(u->uid) ? NULL : "system-account";
}

/* Nobody shuts oneself out, nor leaves the computer without administrators. */
static const char *may_leave(const User *u, const char *group)
{
    if (!in_group(u->login, group)) return NULL;
    if (u->uid == peer.uid) return "own-account";
    return others_in(group, u->login) ? NULL : "last-administrator";
}

static const char *may_shut_out(const User *u)
{
    const char *bad;
    if (u->uid == peer.uid) return "own-account";
    if ((bad = may_leave(u, MANAGERS))) return bad;
    return may_leave(u, admin_group());
}

static const char *create_user(const Request *r)
{
    const char *login = field(r, "login"), *name = field(r, "name"), *password = field(r, "password");
    const char *groups = field(r, "groups"), *shell = field(r, "shell"), *bad;
    const char *chosen = field(r, "home");
    char base[PATH_MAX], home[PATH_MAX];
    struct stat st;
    Names names = { 0 };
    User u;
    if (!login || !name || !password) return "bad-request";
    if (!good_login(login)) return "bad-login";
    if (!good_name(name)) return "bad-name";
    if (!good_password(password)) return "weak-password";
    if (getpwnam(login) || getgrnam(login)) return "login-exists";
    if (shell && !good_shell(shell)) return "bad-shell";
    if (groups && (bad = read_groups(groups, &names))) return bad;
    if (chosen) snprintf(home, sizeof home, "%s", chosen);
    else {
        home_base(base, sizeof base);
        if ((size_t)snprintf(home, sizeof home, "%s/%s", base, login) >= sizeof home) return "bad-home";
    }
    if (!good_home(home)) return "bad-home";
    /* A folder left by someone else would be handed to the new user. */
    if (!lstat(home, &st)) return "home-exists";
#ifdef __linux__
    const char *argv[16] = { "/usr/sbin/useradd", "-m", "-U", "-c", name, "-d", home };
    int n = 7;
    if (shell) { argv[n++] = "-s"; argv[n++] = shell; }
    argv[n++] = "--";
    argv[n++] = login;
    if ((bad = run(NULL, argv))) return bad;
#else
    const char *argv[20] = { PW, "useradd", "-n", login, "-c", name, "-m", "-M", "0750", "-d", home, "-s", shell ? shell : "/bin/sh" };
    if ((bad = run(NULL, argv))) return bad;
#endif
    bad = set_password(login, password);
    if (!bad && names.count) bad = set_groups(login, &names);
    if (bad) {                                  /* nothing is left half done */
        char why[sizeof detail];
        struct passwd *p = getpwnam(login);
        memcpy(why, detail, sizeof why);
        if (p && !copy_user(p, &u) && is_person(u.uid)) {
#ifdef __linux__
            RUN(NULL, "/usr/sbin/userdel", "-r", "--", login);
#else
            RUN(NULL, PW, "userdel", "-n", login, "-r");
#endif
        }
        memcpy(detail, why, sizeof why);
    }
    return bad;
}

static const char *modify_user(const Request *r)
{
    const char *name = field(r, "name"), *shell = field(r, "shell"), *groups = field(r, "groups");
    const char *enabled = field(r, "enabled"), *home = field(r, "home"), *bad;
    Names before, after;
    User u;
    if ((bad = find_user(r, &u))) return bad;
    /* Everything is checked before the first change. */
    if (name && !good_name(name)) return "bad-name";
    if (shell && !good_shell(shell)) return "bad-shell";
    if (enabled && strcmp(enabled, "0") && strcmp(enabled, "1")) return "bad-request";
    if (enabled && *enabled == '0' && !u.locked && (bad = may_shut_out(&u))) return bad;
    if (groups) {
        if ((bad = read_groups(groups, &after))) return bad;
        groups_of(u.login, &before);
        const char *kept[] = { MANAGERS, admin_group() };
        for (int i = 0; i < 2; i++)
            if (has(&before, kept[i]) && !has(&after, kept[i]) && (bad = may_leave(&u, kept[i]))) return bad;
    }
    if (home && !strcmp(home, u.home)) home = NULL;
    if (home && (bad = may_have_home(&u, home))) return bad;
    if (home && (bad = set_home(&u, home))) return bad;
    if (name) {
        /* After the name, separated by commas, there may be an office and telephones. */
        char gecos[700];
        const char *rest = strchr(u.gecos, ',');
        snprintf(gecos, sizeof gecos, "%s%s", name, rest ? rest : "");
#ifdef __linux__
        bad = RUN(NULL, "/usr/sbin/usermod", "-c", gecos, "--", u.login);
#else
        bad = RUN(NULL, PW, "usermod", "-n", u.login, "-c", gecos);
#endif
    }
    if (!bad && shell)
#ifdef __linux__
        bad = RUN(NULL, "/usr/sbin/usermod", "-s", shell, "--", u.login);
#else
        bad = RUN(NULL, PW, "usermod", "-n", u.login, "-s", shell);
#endif
    if (!bad && groups) bad = set_groups(u.login, &after);
    if (!bad && enabled) bad = set_enabled(&u, *enabled == '1');
    return bad;
}

static const char *change_password(const Request *r)
{
    const char *password = field(r, "password"), *bad;
    User u;
    if (!password) return "bad-request";
    if ((bad = find_user(r, &u))) return bad;
    if (!good_password(password)) return "weak-password";
    if (u.locked) return "user-disabled";       /* a new password would enable it */
    return set_password(u.login, password);
}

static const char *delete_user(const Request *r)
{
    const char *home = field(r, "delete-home"), *bad;
    struct stat st;
    User u;
    if ((bad = find_user(r, &u)) || (bad = may_shut_out(&u))) return bad;
    if (is_busy(&u)) return "user-busy";
    int remove = home && !strcmp(home, "1");
    if (remove && lstat(u.home, &st)) remove = 0;       /* there is none */
    if (remove && !home_is_own(&u)) return "home-unsafe";
#ifdef __linux__
    return remove ? RUN(NULL, "/usr/sbin/userdel", "-r", "--", u.login) : RUN(NULL, "/usr/sbin/userdel", "--", u.login);
#else
    return remove ? RUN(NULL, PW, "userdel", "-n", u.login, "-r") : RUN(NULL, PW, "userdel", "-n", u.login);
#endif
}

static const char *create_group(const Request *r)
{
    const char *name = field(r, "group");
    if (!name) return "bad-request";
    if (!good_login(name)) return "bad-login";
    if (getgrnam(name)) return "group-exists";
#ifdef __linux__
    return RUN(NULL, "/usr/sbin/groupadd", "--", name);
#else
    return RUN(NULL, PW, "groupadd", "-n", name);
#endif
}

static const char *delete_group(const Request *r)
{
    const char *name = field(r, "group");
    struct group *g;
    struct passwd *p;
    int used = 0;
    if (!name) return "bad-request";
    if (!(g = getgrnam(name))) return "no-such-group";
    gid_t gid = g->gr_gid;
    if (!is_person(gid) || !strcmp(name, MANAGERS) || !strcmp(name, admin_group())) return "system-account";
    setpwent();
    while ((p = getpwent())) used |= p->pw_gid == gid;
    endpwent();
    if (used) return "group-in-use";
#ifdef __linux__
    return RUN(NULL, "/usr/sbin/groupdel", "--", name);
#else
    return RUN(NULL, PW, "groupdel", "-n", name);
#endif
}

/* The logins that are disabled: only root can read it. */
static void list_disabled(void)
{
    static char list[1024][33];
    struct passwd *p;
    int n = 0;
    setpwent();
    while ((p = getpwent()) && n < 1024)
        if (is_person(p->pw_uid) && strlen(p->pw_name) < 33) strcpy(list[n++], p->pw_name);
    endpwent();
    send_all("ok\n");
    for (int i = 0; i < n; i++)
        if ((p = getpwnam(list[i])) && is_locked(p)) { send_all(list[i]); send_all("\n"); }
    send_all("\n");
}

/* ---- Who asks ---- */

static int converse(int n, const struct pam_message **messages, struct pam_response **responses, void *password)
{
    struct pam_response *list = n > 0 && n <= PAM_MAX_NUM_MSG ? calloc((size_t)n, sizeof *list) : NULL;
    if (!list) return PAM_CONV_ERR;
    for (int i = 0; i < n; i++)
        if (messages[i]->msg_style == PAM_PROMPT_ECHO_OFF) list[i].resp = strdup(password);
    *responses = list;
    return PAM_SUCCESS;
}

static int password_is_right(const char *password)
{
    struct pam_conv conv = { converse, (void *)(uintptr_t)password };
    pam_handle_t *pam = NULL;
    int r = pam_start("usermanager", peer.login, &conv, &pam);
    if (r == PAM_SUCCESS) r = pam_authenticate(pam, PAM_SILENT | PAM_DISALLOW_NULL_AUTHTOK);
    if (r == PAM_SUCCESS) r = pam_acct_mgmt(pam, PAM_SILENT);
    if (pam) pam_end(pam, r);
    return r == PAM_SUCCESS;
}

static uid_t peer_uid(int fd)
{
#ifdef __linux__
    struct ucred c;
    socklen_t n = sizeof c;
    return getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &c, &n) ? (uid_t)-1 : c.uid;
#else
    uid_t uid;
    gid_t gid;
    return getpeereid(fd, &uid, &gid) ? (uid_t)-1 : uid;
#endif
}

/* ---- Conversation ---- */

/* Reads up to the empty line. Returns 0, or -1 if there is nothing more. */
static int read_request(char *buffer, Request *r)
{
    size_t n = 0;
    char *line, *rest;
    memset(r, 0, sizeof *r);
    for (;;) {
        ssize_t got = read(client, buffer + n, 1);
        if (got < 0 && errno == EINTR) continue;
        if (got <= 0 || !buffer[n]) return -1;
        n++;
        if (n >= 2 && buffer[n - 1] == '\n' && buffer[n - 2] == '\n') break;
        if (n == MAX_REQUEST - 1) return -1;
    }
    buffer[n - 2] = 0;
    rest = buffer;
    while ((line = strsep(&rest, "\n"))) {
        char *space = strchr(line, ' ');
        if (!space || r->count == MAX_FIELDS) return -1;
        *space = 0;
        r->key[r->count] = line;
        r->value[r->count++] = space + 1;
    }
    return 0;
}

static void talk(uid_t uid)
{
    static const struct { const char *name; const char *(*make)(const Request *); } operations[] = {
        { "create-user", create_user }, { "modify-user", modify_user }, { "set-password", change_password },
        { "delete-user", delete_user }, { "create-group", create_group }, { "delete-group", delete_group } };
    static char buffer[MAX_REQUEST];
    struct timeval idle = { AUTH_SECONDS, 0 };
    struct timespec now;
    time_t until = 0;
    int failures = 0;
    Request r;
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &idle, sizeof idle);
    setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &idle, sizeof idle);
    if (copy_user(getpwuid(uid), &peer)) return;

    while (!read_request(buffer, &r)) {
        const char *op = field(&r, "op"), *code = "bad-request";
        const char *what = field(&r, "login") ? field(&r, "login") : field(&r, "group");
        clock_gettime(CLOCK_MONOTONIC, &now);
        /* Asked each time: he may have been removed from the group. */
        if (uid != 0 && !in_group(peer.login, MANAGERS)) { answer("not-allowed"); explicit_bzero(buffer, sizeof buffer); continue; }
        if (op && !strcmp(op, "authenticate")) {
            const char *password = field(&r, "password");
            int right = password && password_is_right(password);
            explicit_bzero(buffer, sizeof buffer);
            if (right) { until = now.tv_sec + AUTH_SECONDS; answer(NULL); syslog(LOG_INFO, "%s authenticated", peer.login); continue; }
            syslog(LOG_WARNING, "wrong password for %s", peer.login);
            sleep(2);
            answer("wrong-password");
            if (++failures == 3) return;
            continue;
        }
        if (op && !strcmp(op, "disabled")) { list_disabled(); continue; }
        if (op && uid != 0 && now.tv_sec >= until) { answer("need-password"); explicit_bzero(buffer, sizeof buffer); continue; }
        for (size_t i = 0; op && i < sizeof operations / sizeof *operations; i++) {
            if (strcmp(op, operations[i].name)) continue;
            int lock = open(LOCK_PATH, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
            if (lock < 0 || flock(lock, LOCK_EX)) { code = "busy"; if (lock >= 0) close(lock); break; }
            *detail = 0;
            code = operations[i].make(&r);
            close(lock);
            syslog(LOG_NOTICE, "%s: %s %s: %s", peer.login, op, what && good_login(what) ? what : "?", code ? code : "done");
            until = now.tv_sec + AUTH_SECONDS;
        }
        answer(code);
        explicit_bzero(buffer, sizeof buffer);
    }
    explicit_bzero(buffer, sizeof buffer);
}

static volatile sig_atomic_t stop;
static void on_stop(int s) { (void)s; stop = 1; }
static void on_child(int s) { (void)s; }

int main(void)
{
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    struct { pid_t pid; uid_t uid; } clients[MAX_CLIENTS] = { { 0, 0 } };
    struct sigaction sa = { .sa_handler = on_stop };
    openlog("usermanagerd", LOG_PID, LOG_AUTH);
#ifndef UM_TEST
    if (geteuid() != 0) { fprintf(stderr, "usermanagerd: it must run as root\n"); return 1; }
#endif
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sa.sa_handler = on_child;
    sigaction(SIGCHLD, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);

    strcpy(address.sun_path, SOCKET_PATH);
    unlink(SOCKET_PATH);
    int listener = socket(AF_UNIX, SOCK_STREAM, 0);
    /* Anyone can connect: who it is gets checked afterwards, against the group. */
    umask(0111);
    if (listener < 0 || bind(listener, (struct sockaddr *)&address, sizeof address) || listen(listener, 16)) {
        syslog(LOG_ERR, "socket: %m");
        perror("usermanagerd: " SOCKET_PATH);
        return 1;
    }
    umask(022);
    fcntl(listener, F_SETFD, FD_CLOEXEC);
    syslog(LOG_INFO, "started");

    while (!stop) {
        int fd = accept(listener, NULL, NULL), place = -1, same = 0;
        for (pid_t pid; (pid = waitpid(-1, NULL, WNOHANG)) > 0; )
            for (int i = 0; i < MAX_CLIENTS; i++) if (clients[i].pid == pid) clients[i].pid = 0;
        if (fd < 0) { if (errno != EINTR) usleep(100000); continue; }
        uid_t uid = peer_uid(fd);
        for (int i = 0; i < MAX_CLIENTS; i++) {
            if (!clients[i].pid) place = i;
            else if (clients[i].uid == uid) same++;
        }
        if (uid == (uid_t)-1 || place < 0 || same >= MAX_PER_USER) { close(fd); continue; }
        pid_t pid = fork();
        if (pid == 0) {
            close(listener);
            signal(SIGCHLD, SIG_DFL);
            signal(SIGTERM, SIG_DFL);
            signal(SIGINT, SIG_DFL);
            fcntl(fd, F_SETFD, FD_CLOEXEC);
            client = fd;
            talk(uid);
            _exit(0);
        }
        if (pid > 0) { clients[place].pid = pid; clients[place].uid = uid; }
        close(fd);
    }
    unlink(SOCKET_PATH);
    syslog(LOG_INFO, "stopped");
    return 0;
}
