# UserManager

*[Léelo en español](README.es.md)*

Users and groups of FreeBSD and Linux, for the
[NEXTSPACE](https://github.com/trunkmaster/nextspace) desktop. It takes its name
and its purpose from the one of NeXT, with a window of its own: the list on the
left, and everything about the person chosen on the right.

- See, search, create, change and delete users and groups.
- The login name is suggested from the name of the person.
- Choose the home folder, and move it later with its files. New ones go in
  `/Users` if the computer has it, as NEXTSPACE does.
- Change passwords, and keep an account without letting it log in.
- Make someone an administrator, with one menu.
- In English and Spanish.

## Screenshots

![The users, and the details of the one chosen](Screenshots/Users.png)

![Creating a user](Screenshots/NewUser.png)

![Deleting a user, with or without the files](Screenshots/DeleteUser.png)

![The groups and their users](Screenshots/Groups.png)

![The information panel](Screenshots/Info.png)

The people in the screenshots are made up.

## Requirements

- NEXTSPACE, whose GNUstep has ARC (clang and libobjc2).
- The PAM headers: `sudo dnf install pam-devel` in Fedora, `sudo apt install
  libpam0g-dev` in Debian. FreeBSD already has them.

It has been tested on Fedora 44 and Debian 13. On FreeBSD 15 the application has
been tested, but the service only with copies of the accounts: try it first on a
computer that does not matter.

## Building and installing

On FreeBSD use `gmake` instead of `make`:

```sh
. /Developer/Makefiles/GNUstep.sh
make
sudo -E make install
```

It also runs from where it is built, with `openapp ./UserManager.app`.

Without the service the accounts are only shown. To install it, and say who may
change them:

```sh
sudo Packaging/install-service.sh USER
```

The service starts now and with the system. To take it away, leaving the
accounts and the group `useradmin` as they are:

```sh
sudo Packaging/install-service.sh --remove
```

| | Linux (systemd) | FreeBSD (rc) |
|---|---|---|
| Program | `/usr/libexec/UserManager/usermanagerd` | `/usr/local/libexec/UserManager/usermanagerd` |
| Service | `/etc/systemd/system/usermanagerd.service` | `/usr/local/etc/rc.d/usermanagerd` |
| PAM | `/etc/pam.d/usermanager` | `/usr/local/etc/pam.d/usermanager` |
| Socket | `/run/usermanager.sock` | `/var/run/usermanager.sock` |
| Messages | `journalctl -u usermanagerd` | `grep usermanagerd /var/log/auth.log` |

## Administrators

An administrator made here belongs to two groups: `useradmin`, which lets them
change the accounts with this application, and `wheel` (`sudo` in Debian).
Whether `wheel` may use `sudo` or `doas` depends on the configuration of those
programs, which UserManager does not touch.

## Security

The application runs as the user. The changes are made by `usermanagerd`, a small
service that runs as root and:

- listens only on a local socket, never on the network;
- obeys only root and the members of `useradmin`, once they have given their own
  password, which is asked again after 5 minutes without changes;
- does not touch the accounts of the system;
- does not let you delete or disable your own account, nor leave the computer
  without administrators;
- uses the tools of the system (`pw` in FreeBSD; `useradd`, `usermod` and the
  others in Linux), never through a shell;
- logs who made each change, but not the passwords.

## Tests

`sudo perl Tests/service.pl` tests the installed service. It creates and deletes
accounts whose names start with `umt`: **run it only on a test computer**.

To see the application with other accounts, without changing anything, give it a
folder with a `passwd` and a `group`:

```sh
openapp ./UserManager.app -UMAccountFiles FOLDER
```

## License

GNU General Public License, version 2 or later: see [LICENSE](LICENSE).
Copyright (C) 2020-2026 Andres Morales.
