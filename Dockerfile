# Alpine Linux with s6-overlay (v3) service management
FROM alpine:3.25

	# Install Apache2 and other stuff needed to access svn via WebDav
	# Install svn and the s6-overlay process supervisor
	# Installing utilities for SVNADMIN frontend (JSON is built into PHP 8; LDAP is enabled via conf.d)
	# Create required folders
	# Create the authentication file for http access
	# Getting SVNADMIN interface
RUN apk add --no-cache apache2 apache2-utils apache2-webdav mod_dav_svn &&\
	apk add --no-cache subversion s6-overlay &&\
	apk add --no-cache wget unzip php84 php84-apache2 php84-session php84-ldap php84-xml &&\
	mkdir -p /run/apache2/ &&\
	mkdir -p /home/svn/ &&\
	mkdir -p /etc/subversion &&\
	touch /etc/subversion/passwd &&\
    wget --no-check-certificate https://github.com/mfreiholz/iF.SVNAdmin/archive/stable-1.6.2.zip &&\
	unzip stable-1.6.2.zip -d /opt &&\
	rm stable-1.6.2.zip &&\
	mv /opt/iF.SVNAdmin-stable-1.6.2 /opt/svnadmin &&\
	ln -s /opt/svnadmin /var/www/localhost/htdocs/svnadmin &&\
	chmod -R 777 /opt/svnadmin/data

# Solve a security issue (https://alpinelinux.org/posts/Docker-image-vulnerability-CVE-2019-5021.html)	
RUN sed -i -e 's/^root::/root:!:/' /etc/shadow

# Fixing https://github.com/mfreiholz/iF.SVNAdmin/issues/118
ADD svnadmin/classes/util/global.func.php /opt/svnadmin/classes/util/global.func.php

# PHP 8 compatibility: curly-brace string offset ($s{0}) is a parse error since PHP 8.0
ADD svnadmin/include/ifcorelib/IF_HtPasswd.class.php /opt/svnadmin/include/ifcorelib/IF_HtPasswd.class.php

# Add services configurations (s6 v3 needs run scripts to be executable)
ADD apache/ /etc/services.d/apache/
ADD subversion/ /etc/services.d/subversion/
RUN chmod +x /etc/services.d/*/run

# Add SVNAuth file
ADD subversion-access-control /etc/subversion/subversion-access-control
RUN chmod a+w /etc/subversion/* && chmod a+w /home/svn

# Add WebDav configuration
ADD dav_svn.conf /etc/apache2/conf.d/dav_svn.conf

# Deny web access to SVNAdmin's data folder (its .htaccess is ignored)
ADD svnadmin.conf /etc/apache2/conf.d/svnadmin.conf

# Set HOME in non /root folder
ENV HOME /home

# Expose ports for http and custom protocol access
EXPOSE 80 443 3690

# s6-overlay init supervises everything in /etc/services.d
ENTRYPOINT ["/init"]
