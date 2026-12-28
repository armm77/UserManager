# Builds with make and with gmake.
CFLAGS ?= -O2
all: usermanagerd
usermanagerd: usermanagerd.c
	$(CC) $(CFLAGS) -Wall -Wextra -D_FORTIFY_SOURCE=2 -fstack-protector-strong -fPIE -pie -o $@ usermanagerd.c -lpam
clean:
	rm -f usermanagerd
