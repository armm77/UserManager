#!/bin/sh
# sudo Packaging/install-service.sh [USER...]
# Builds and starts the service that changes the accounts, and lets those users use it.
# With --remove, stops it and takes it away; the group "useradmin" stays.
set -e
cd "$(dirname "$0")/.."
[ "$(id -u)" = 0 ] || { echo "Run it with sudo."; exit 1; }
case $(uname -s) in
Linux)   BIN=/usr/libexec/UserManager; PAM=/etc/pam.d/usermanager ;;
FreeBSD) BIN=/usr/local/libexec/UserManager; PAM=/usr/local/etc/pam.d/usermanager ;;
*) echo "Only for Linux and FreeBSD."; exit 1 ;;
esac
UNIT=/etc/systemd/system/usermanagerd.service
RC=/usr/local/etc/rc.d/usermanagerd

if [ "$1" = --remove ]; then
	if [ "$(uname -s)" = Linux ]; then
		systemctl disable --now usermanagerd 2>/dev/null || true
		rm -f $UNIT
		systemctl daemon-reload
	else
		service usermanagerd stop 2>/dev/null || true
		sysrc -x usermanagerd_enable 2>/dev/null || true
		rm -f $RC
	fi
	rm -rf $BIN $PAM
	echo "Removed. The group useradmin stays."
	exit 0
fi

for u; do id "$u" >/dev/null; done
make -C Service
mkdir -p $BIN $(dirname $PAM)
install -m 755 Service/usermanagerd $BIN/usermanagerd.new
mv -f $BIN/usermanagerd.new $BIN/usermanagerd

if [ "$(uname -s)" = Linux ]; then
	getent group useradmin >/dev/null || groupadd -r useradmin
	if [ -f /etc/pam.d/common-auth ]; then
		printf '@include common-auth\n@include common-account\n' > $PAM
	else
		printf 'auth include system-auth\naccount include system-auth\n' > $PAM
	fi
	for u; do usermod -aG useradmin "$u"; done
	cat > $UNIT <<U
[Unit]
Description=Changes of accounts for UserManager

[Service]
ExecStart=$BIN/usermanagerd
KillMode=process
Restart=on-failure

[Install]
WantedBy=multi-user.target
U
	systemctl daemon-reload
	systemctl enable usermanagerd
	systemctl restart usermanagerd
else
	pw groupshow useradmin >/dev/null 2>&1 || pw groupadd useradmin -g 390 || pw groupadd useradmin
	printf 'auth include system\naccount include system\n' > $PAM
	for u; do pw groupmod useradmin -m "$u"; done
	cat > $RC <<'U'
#!/bin/sh
# PROVIDE: usermanagerd
# REQUIRE: LOGIN
# KEYWORD: shutdown
. /etc/rc.subr
name=usermanagerd
rcvar=usermanagerd_enable
load_rc_config $name
: ${usermanagerd_enable:=NO}
pidfile=/var/run/usermanagerd.pid
command=/usr/sbin/daemon
command_args="-P $pidfile -r -f /usr/local/libexec/UserManager/usermanagerd"
run_rc_command "$1"
U
	chmod 555 $RC
	sysrc usermanagerd_enable=YES
	service usermanagerd restart
fi
echo "Installed. Can change accounts: $(getent group useradmin | cut -d: -f4)"
