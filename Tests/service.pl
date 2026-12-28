#!/usr/bin/perl
# sudo perl Tests/service.pl   Tests the installed service. ONLY on a test machine:
# it creates and deletes accounts whose names start with "umt".
use strict; use warnings; use IO::Socket::UNIX;
my $linux = $^O eq 'linux';
my $path = ($linux ? '/run' : '/var/run') . '/usermanager.sock';
my $admin = (getgrnam('sudo') && $linux) ? 'sudo' : 'wheel';
my ($good, $bad) = (0, 0);
my $pw = 'Prueba-123 á:x';
sub check { my ($name, $got, $want) = @_; my $ok = ref $want ? $got =~ $want : $got eq $want;
    $ok ? $good++ : $bad++; printf "%s %s%s\n", $ok ? 'ok  ' : 'FAIL', $name, $ok ? '' : " -> \"$got\"" }
sub sh { my $o = `@_ 2>&1`; $o }
sub talk { my ($user, @requests) = @_;         # as that user, all in one connection
    pipe(my $r, my $w); my $pid = fork();
    if (!$pid) { close $r; if ($user ne 'root') { my @p = getpwnam($user); $( = $p[3]; $) = "$p[3] $p[3]"; $< = $> = $p[2]; }
        my $s = IO::Socket::UNIX->new(Peer => $path) or do { print $w "no-connection\n"; exit };
        for my $q (@requests) { my $t = ref $q ? join('', map { "$q->[$_*2] $q->[$_*2+1]\n" } 0 .. $#$q / 2) . "\n" : $q;
            print $s $t; my $a = ''; while (defined(my $l = <$s>)) { last if $l eq "\n"; chomp $l; $a .= $a eq '' ? $l : "|$l" } print $w ($a eq '' ? 'closed' : $a), "\n"; }
        close $w; exit }
    close $w; my @a = <$r>; chomp @a; waitpid $pid, 0; wantarray ? @a : $a[-1] }
our @auth = (op => 'authenticate', password => $pw);
sub ask { my ($user, @q) = @_; my @a = talk($user, [@auth], [@q]); $a[1] // $a[0] }
sub mk { my $u = shift; talk('root', [op => 'create-user', login => $u, name => "Test $u", password => $pw, @_]) }
sub entry { my @p = getpwnam(shift); \@p }
sub members { my @g = getgrnam(shift); " $g[3] " }

check 'service answers', scalar(talk('root', [op => 'disabled'])), qr/^ok/;
check 'root creates a manager', mk('umt1', groups => "useradmin,$admin"), 'ok';
check 'and a plain user', mk('umt2'), 'ok';
check 'outsider is refused', scalar(talk('umt2', [@auth])), 'error not-allowed';
check 'outsider cannot list', scalar(talk('umt2', [op => 'disabled'])), 'error not-allowed';
check 'password needed', scalar(talk('umt1', [op => 'delete-user', login => 'umt2'])), 'error need-password';
check 'wrong password', scalar(talk('umt1', [op => 'authenticate', password => 'nope-nope'])), 'error wrong-password';
check 'still closed after it', scalar(talk('umt1', [op => 'authenticate', password => 'x'], [op => 'delete-user', login => 'umt2'])), 'error need-password';

check 'create', ask('umt1', op => 'create-user', login => 'umt3', name => 'Ana López Ñu', password => $pw), 'ok';
my $e = entry('umt3');
check 'full name', $e->[6], 'Ana López Ñu';
check 'home exists and is his', (stat $e->[7])[4] // 'none', $e->[2];
check 'home is private', sprintf('%o', (stat $e->[7])[2] & 07), '0';
check 'own group', scalar(getgrgid $e->[3]), 'umt3';
check 'his password works', scalar(talk('umt3', [@auth])), 'error not-allowed';
check 'login taken', ask('umt1', op => 'create-user', login => 'umt3', name => 'X', password => $pw), 'error login-exists';
check 'login of a group', ask('umt1', op => 'create-user', login => $admin, name => 'X', password => $pw), 'error login-exists';
for my $l ('-rf', 'Umt', '9a', 'a b', 'a:b', '../x', 'ñu', 'a' x 33, '', 'a;id', '$(id)') {
    check "bad login \"$l\"", ask('umt1', op => 'create-user', login => $l, name => 'X', password => $pw), 'error bad-login' }
for my $n ('a:0:0', "a\tb", 'a,b', '&', "\xff\xfe", '', 'x' x 129) {
    check 'bad name', ask('umt1', op => 'create-user', login => 'umt9', name => $n, password => $pw), 'error bad-name' }
check 'weak password', ask('umt1', op => 'create-user', login => 'umt9', name => 'X', password => 'corta'), 'error weak-password';
check 'bad shell', ask('umt1', op => 'create-user', login => 'umt9', name => 'X', password => $pw, shell => '/bin/ls'), 'error bad-shell';
check 'unknown group', ask('umt1', op => 'create-user', login => 'umt9', name => 'X', password => $pw, groups => 'nada,-x'), 'error no-such-group';
(my $base = $e->[7]) =~ s,/umt3$,,; mkdir "$base/umt9";
check 'existing home', ask('umt1', op => 'create-user', login => 'umt9', name => 'X', password => $pw), 'error home-exists'; rmdir "$base/umt9";
check 'nothing was created', defined getpwnam('umt9') ? 'yes' : 'no', 'no';

check 'create group', ask('umt1', op => 'create-group', group => 'umtg'), 'ok';
check 'group exists', ask('umt1', op => 'create-group', group => 'umtg'), 'error group-exists';
check 'rename and groups', ask('umt1', op => 'modify-user', login => 'umt3', name => 'Ana', groups => 'umtg'), 'ok';
check 'new name', entry('umt3')->[6], 'Ana';
check 'is a member', members('umtg'), qr/ umt3 /;
check 'other fields stay', entry('umt3')->[8], $e->[8];
check 'leave all groups', ask('umt1', op => 'modify-user', login => 'umt3', groups => ''), 'ok';
check 'is no member', members('umtg') =~ / umt3 / ? 'yes' : 'no', 'no';
check 'new shell', ask('umt1', op => 'modify-user', login => 'umt3', shell => '/bin/sh'), 'ok';
check 'shell is set', entry('umt3')->[8], '/bin/sh';
check 'delete group', ask('umt1', op => 'delete-group', group => 'umtg'), 'ok';
check 'main group stays', ask('umt1', op => 'delete-group', group => 'umt3'), 'error group-in-use';
check 'group of system stays', ask('umt1', op => 'delete-group', group => $admin), 'error system-account';

my $where = -d '/Users' ? '/Users' : '/home';
check 'home in the usual place', $e->[7], $linux || -d '/Users' ? qr,^$where/umt3$, : qr,/umt3$,;
for my $h ('/etc/umt9', '/tmp/umt9', '/umt9', 'umt9', "$where/../umt9", "$where/umt9/", "$where//umt9", '/nada/umt9', "$where/-x", "$where/a b", "$e->[7]/umt9", '/var/tmp/umt9', '/root/umt9') {
    check "bad home $h", ask('umt1', op => 'create-user', login => 'umt9', name => 'X', password => $pw, home => $h), 'error bad-home';
    check "bad new home $h", ask('umt1', op => 'modify-user', login => 'umt3', home => $h), 'error bad-home' }
mkdir '/umtdir', 0755; symlink '/tmp', '/umtdir/liga';
check 'home through a link to /tmp', ask('umt1', op => 'modify-user', login => 'umt3', home => '/umtdir/liga/x'), 'error bad-home';
unlink '/umtdir/liga';
sh("echo hola > $e->[7]/carta; chown umt3 $e->[7]/carta");
check 'move home', ask('umt1', op => 'modify-user', login => 'umt3', home => '/umtdir/otra'), 'ok';
check 'home is noted', entry('umt3')->[7], '/umtdir/otra';
check 'files went with it', sh('cat /umtdir/otra/carta'), "hola\n";
check 'still his', join(',', (stat '/umtdir/otra/carta')[4], (stat '/umtdir/otra')[4]), "$e->[2],$e->[2]";
check 'old one is gone', -e $e->[7] ? 'yes' : 'no', 'no';
check 'home of another taken', ask('umt1', op => 'modify-user', login => 'umt3', home => entry('umt2')->[7]), 'error home-exists';
mkdir $e->[7]; check 'folder of root taken', ask('umt1', op => 'modify-user', login => 'umt3', home => $e->[7]), 'error home-exists'; rmdir $e->[7];
check 'move it back', ask('umt1', op => 'modify-user', login => 'umt3', home => $e->[7]), 'ok';
check 'files are back', sh("cat $e->[7]/carta"), "hola\n";
check 'create in a chosen place', ask('umt1', op => 'create-user', login => 'umt4', name => 'X', password => $pw, home => '/umtdir/cuatro'), 'ok';
check 'it is there', -d '/umtdir/cuatro' ? 'yes' : 'no', 'yes';
rename '/umtdir/cuatro', '/umtdir/cinco';
check 'use a folder that is his', ask('umt1', op => 'modify-user', login => 'umt4', home => '/umtdir/cinco'), 'ok';
rename '/umtdir/cinco', '/umtdir/fuera';
check 'make one if there was none', ask('umt1', op => 'modify-user', login => 'umt4', home => '/umtdir/seis'), 'ok';
check 'his and private', sprintf('%d %o', (stat '/umtdir/seis')[4] == entry('umt4')->[2], (stat '/umtdir/seis')[2] & 0777), '1 700';
check 'delete it too', ask('umt1', op => 'delete-user', login => 'umt4', 'delete-home' => 1), 'ok';
sh('rm -rf /umtdir');

check 'password of another', ask('umt1', op => 'set-password', login => 'umt3', password => 'Otra-clave-9'), 'ok';
ask('umt1', op => 'modify-user', login => 'umt3', groups => 'useradmin');
check 'old password no longer', scalar(talk('umt3', [@auth])), 'error wrong-password';
check 'new password works', scalar(talk('umt3', [op => 'authenticate', password => 'Otra-clave-9'])), 'ok';
check 'disable', ask('umt1', op => 'modify-user', login => 'umt3', enabled => 0), 'ok';
check 'listed as disabled', scalar(talk('umt1', [op => 'disabled'])), qr/\|umt3\b/;
check 'disabled cannot enter', scalar(talk('umt3', [op => 'authenticate', password => 'Otra-clave-9'])), 'error wrong-password';
check 'no password while disabled', ask('umt1', op => 'set-password', login => 'umt3', password => $pw), 'error user-disabled';
check 'enable', ask('umt1', op => 'modify-user', login => 'umt3', enabled => 1), 'ok';
check 'enabled with its password', scalar(talk('umt3', [op => 'authenticate', password => 'Otra-clave-9'])), 'ok';

check 'root is not touched', ask('umt1', op => 'set-password', login => 'root', password => $pw), 'error system-account';
check 'nor daemon', ask('umt1', op => 'delete-user', login => 'daemon'), 'error system-account';
check 'not oneself: delete', ask('umt1', op => 'delete-user', login => 'umt1'), 'error own-account';
check 'not oneself: disable', ask('umt1', op => 'modify-user', login => 'umt1', enabled => 0), 'error own-account';
check 'not oneself: leave', ask('umt1', op => 'modify-user', login => 'umt1', groups => ''), 'error own-account';
check 'refused before changing anything', ask('umt1', op => 'modify-user', login => 'umt1', name => 'Cambiado', groups => ''), 'error own-account';
check 'name unchanged', entry('umt1')->[6], 'Test umt1';
check 'unknown user', ask('umt1', op => 'delete-user', login => 'umt9'), 'error no-such-user';

if (my $pid = fork()) { sleep 1; check 'busy user does not move', ask('umt1', op => 'modify-user', login => 'umt3', home => "$where/umt9"), 'error user-busy'; check 'busy user', ask('umt1', op => 'delete-user', login => 'umt3'), 'error user-busy'; kill 9, $pid; waitpid $pid, 0 }
else { my $u = entry('umt3')->[2]; $< = $> = $u; exec 'sleep', '30' }
$e = entry('umt3'); my $other = entry('umt2')->[2];
chown $other, -1, $e->[7]; check 'home of another', ask('umt1', op => 'delete-user', login => 'umt3', 'delete-home' => 1), 'error home-unsafe'; chown $e->[2], -1, $e->[7];
check 'delete, keep home', ask('umt1', op => 'delete-user', login => 'umt3'), 'ok';
check 'home kept', -d $e->[7] ? 'yes' : 'no', 'yes'; sh("rm -rf $e->[7]") if $e->[7] =~ m,/umt3$,;
$e = entry('umt2');
check 'delete with home', ask('umt1', op => 'delete-user', login => 'umt2', 'delete-home' => 1), 'ok';
check 'home gone', -d $e->[7] ? 'yes' : 'no', 'no';
check 'account gone', defined getpwnam('umt2') ? 'yes' : 'no', 'no';

check 'rubbish', scalar(talk('umt1', "hola\n\n")), 'closed';
check 'too long', scalar(talk('umt1', 'a ' . 'b' x 9000 . "\n\n")), qr/closed|no-connection|^$/;
check 'unknown operation', ask('umt1', op => 'nada'), 'error bad-request';
check 'twelve fields at most', scalar(talk('umt1', join('', map { "k$_ v\n" } 1 .. 13) . "\n")), 'closed';
check 'three failures close', (talk('umt1', ([op => 'authenticate', password => 'x']) x 3, [op => 'disabled']))[3] // 'closed', 'closed';
check 'service is still up', scalar(talk('root', [op => 'disabled'])), qr/^ok/;
$e = entry('umt1'); check 'root deletes the manager', scalar(talk('root', [op => 'delete-user', login => 'umt1', 'delete-home' => 1])), qr/^(ok|error last-administrator)$/;
if (getpwnam 'umt1') { sh($linux ? 'userdel -r umt1' : 'pw userdel umt1 -r') }
my $log = $linux ? sh('journalctl -u usermanagerd --since -10min') : sh('grep usermanagerd /var/log/auth.log');
check 'no password in the log', $log =~ /Prueba-123|Otra-clave/ ? 'yes' : 'no', 'no';
check 'changes are logged', $log, qr/umt1: create-user umt3: done/;
print "$good right, $bad wrong\n"; exit($bad != 0);
