# UserManager

*[Read it in English](README.md)*

Usuarios y grupos de FreeBSD y Linux, para el escritorio
[NEXTSPACE](https://github.com/trunkmaster/nextspace). Toma el nombre y el
propósito del que tenía NeXT, con una ventana propia: la lista a la izquierda y,
a la derecha, todo lo de la persona elegida.

- Ver, buscar, crear, cambiar y borrar usuarios y grupos.
- El nombre de acceso se propone a partir del nombre de la persona.
- Elegir la carpeta personal, y moverla después con sus archivos. Las nuevas van
  en `/Users` si el equipo la tiene, como hace NEXTSPACE.
- Cambiar contraseñas, y conservar una cuenta sin dejarla entrar.
- Hacer administrador a alguien, con un solo menú.
- En español y en inglés.

## Capturas

La aplicación sale en el idioma del escritorio; aquí está en inglés.

![Los usuarios y los datos del elegido](Screenshots/Users.png)

![Crear un usuario](Screenshots/NewUser.png)

![Borrar un usuario, con sus archivos o sin ellos](Screenshots/DeleteUser.png)

![Los grupos y sus usuarios](Screenshots/Groups.png)

![El panel de información](Screenshots/Info.png)

Las personas de las capturas son inventadas.

## Requisitos

- NEXTSPACE, cuyo GNUstep tiene ARC (clang y libobjc2).
- Las cabeceras de PAM: `sudo dnf install pam-devel` en Fedora, `sudo apt install
  libpam0g-dev` en Debian. FreeBSD ya las trae.

Está probada en Fedora 44 y Debian 13. En FreeBSD 15 se ha probado la aplicación,
pero el servicio solo con copias de las cuentas: pruébalo antes en un equipo que
no importe.

## Compilar e instalar

En FreeBSD usa `gmake` en lugar de `make`:

```sh
. /Developer/Makefiles/GNUstep.sh
make
sudo -E make install
```

También funciona desde donde se compila, con `openapp ./UserManager.app`.

Sin el servicio, las cuentas solo se ven. Para instalarlo e indicar quién puede
cambiarlas:

```sh
sudo Packaging/install-service.sh USUARIO
```

El servicio arranca ahora y con el sistema. Para quitarlo, dejando como están las
cuentas y el grupo `useradmin`:

```sh
sudo Packaging/install-service.sh --remove
```

| | Linux (systemd) | FreeBSD (rc) |
|---|---|---|
| Programa | `/usr/libexec/UserManager/usermanagerd` | `/usr/local/libexec/UserManager/usermanagerd` |
| Servicio | `/etc/systemd/system/usermanagerd.service` | `/usr/local/etc/rc.d/usermanagerd` |
| PAM | `/etc/pam.d/usermanager` | `/usr/local/etc/pam.d/usermanager` |
| Socket | `/run/usermanager.sock` | `/var/run/usermanager.sock` |
| Mensajes | `journalctl -u usermanagerd` | `grep usermanagerd /var/log/auth.log` |

## Administradores

Un administrador creado aquí pertenece a dos grupos: `useradmin`, que le permite
cambiar las cuentas con esta aplicación, y `wheel` (`sudo` en Debian). Que `wheel`
pueda usar `sudo` o `doas` depende de la configuración de esos programas, que
UserManager no toca.

## Seguridad

La aplicación funciona con los permisos del usuario. Los cambios los hace
`usermanagerd`, un servicio pequeño que funciona como root y que:

- escucha solo en un socket local, nunca en la red;
- obedece solo a root y a los miembros de `useradmin`, cuando han dado su propia
  contraseña, que se vuelve a pedir tras 5 minutos sin cambios;
- no toca las cuentas del sistema;
- no deja borrar ni desactivar tu propia cuenta, ni dejar el equipo sin
  administradores;
- usa las herramientas del sistema (`pw` en FreeBSD; `useradd`, `usermod` y las
  demás en Linux), nunca a través de un shell;
- registra quién hizo cada cambio, pero no las contraseñas.

## Pruebas

`sudo perl Tests/service.pl` prueba el servicio instalado. Crea y borra cuentas
cuyo nombre empieza por `umt`: **ejecútalo solo en un equipo de pruebas**.

Para ver la aplicación con otras cuentas, sin cambiar nada, dale una carpeta con
un `passwd` y un `group`:

```sh
openapp ./UserManager.app -UMAccountFiles CARPETA
```

## Licencia

Licencia Pública General de GNU, versión 2 o posterior: consulta
[LICENSE](LICENSE). Copyright (C) 2020-2026 Andrés Morales.
