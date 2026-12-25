# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Docker image that serves Subversion over two protocols at once, plus a web admin UI:
- **WebDAV / HTTP** (`http://host/svn`) via Apache + `mod_dav_svn`, port 80
- **svn://** via `svnserve`, port 3690
- **iF.SVNAdmin** web UI (`http://host/svnadmin`), PHP 8.4 served by the same Apache

The upstream project (`elleflorio/svn-server`) is discontinued/archived; this repo is a fork. There is no application code, test suite, or linter: the "build" is the Dockerfile.

## Commands

```sh
# Build (native arm64 on Apple Silicon; pass --platform linux/amd64 for Intel hosts)
docker build --platform linux/arm64 -t svn-server .

# Run (named volumes for config are required; /home/svn may be a bind mount or a volume)
docker run -d --name svn-server -p 80:80 -p 3690:3690 \
  -v <hostpath>:/home/svn \
  -v svn_config:/etc/subversion \
  -v svnadmin_config:/opt/svnadmin/data \
  svn-server

# Add a WebDAV user
docker exec -t svn-server htpasswd -b /etc/subversion/passwd <username> <password>

# Smoke test
curl -u <user>:<pass> http://localhost/svn/   # should list (empty) parent path
svn info svn://localhost:3690                  # should connect, report no repository

# Syntax-check all SVNAdmin PHP against the image's PHP version
docker exec svn-server sh -c 'find /opt/svnadmin -name "*.php" -exec php84 -l {} \; | grep -v "^No syntax"'
```

## Architecture

- **Base image:** plain `alpine:3.25` with Alpine's `s6-overlay` package (**v3**). `ENTRYPOINT ["/init"]` starts s6, which runs every service directory copied into `/etc/services.d/` (v3's "legacy services" path).
- **Services:** `apache/run` and `subversion/run` are s6 run scripts. In s6-overlay v3 the shebang must be `#!/command/with-contenv sh` (not `/usr/bin/...`), the file must be executable (git stores them as 644, so the Dockerfile runs `chmod +x`), and the script must `exec` a foreground process. Apache is started as `httpd -DFOREGROUND`, because Alpine's `apache2` package no longer ships `apachectl`. To add a long-running process, add a new `<name>/run` directory and an `ADD <name>/ /etc/services.d/<name>/` line in the Dockerfile.
- **PHP packages** are version-prefixed (`php84-*`). JSON is built into PHP 8 (there is no `php84-json`), and extensions enable themselves through `/etc/php84/conf.d/`, so there's no `php.ini` editing. Changing the PHP version means changing every prefix, including `php84 -l` above.
- **Shared state between the two protocols:** both serve `/home/svn` as the parent of all repositories (`SVNParentPath` in `dav_svn.conf`, `-r /home/svn` in `subversion/run`). Authentication is **not** shared: HTTP uses `/etc/subversion/passwd` (htpasswd) and `subversion-access-control` (authz); `svnserve` uses each repository's own `conf/svnserve.conf`.
- **SVNAdmin:** downloaded at build time from GitHub (`iF.SVNAdmin stable-1.6.2`) into `/opt/svnadmin` and symlinked into Apache's htdocs. Its settings persist in `/opt/svnadmin/data`. Files under `svnadmin/` mirror upstream paths and are full replacements copied over the download by the Dockerfile; edit them as forks of upstream, not as original code:
  - `classes/util/global.func.php`: fixes iF.SVNAdmin issue #118.
  - `include/ifcorelib/IF_HtPasswd.class.php`: PHP 8 fix (`$s{0}` → `$s[0]`, which is a parse error in PHP 8). This is the code SVNAdmin uses to manage htpasswd users.
- **`svnadmin.conf`** denies web access to SVNAdmin's `data/` folder, because Apache runs with `AllowOverride None` and ignores its `.htaccess`. `<Directory>` must use the path through the htdocs symlink (`/var/www/localhost/htdocs/svnadmin/data`). The real path `/opt/svnadmin/data` silently doesn't match.
- **Volume gotcha:** `/etc/subversion` and `/opt/svnadmin/data` are populated at build time (`passwd`, `subversion-access-control`, SVNAdmin's default data). They must be **named** volumes, because Docker copies image contents into an empty named volume but a bind mount hides them. Changes to these files in the repo will not reach a container whose named volume already exists.
- **Permissions:** the Dockerfile deliberately makes `/etc/subversion/*`, `/home/svn` and `/opt/svnadmin/data` world-writable so Apache/PHP (SVNAdmin) can edit auth files and create repos. Keep that in mind when you tighten security.
