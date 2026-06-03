#!/bin/sh

set -e

RUNTIME=/runtime
DTU="python3 $RUNTIME/dtu.py"

: ${KEYSTONE_DB_HOST:=database}
export KEYSTONE_DB_HOST

echo "* generating config files from templates"
$DTU -o /etc/keystone/keystone.conf $RUNTIME/keystone.j2.conf
$DTU -o /root/clouds.yaml $RUNTIME/clouds.j2.yaml

echo "* initializing fernet tokens"
install -d -o root -g keystone -m 770 /etc/keystone/fernet-keys
runuser -u keystone -- keystone-manage fernet_setup \
	--keystone-user keystone \
	--keystone-group keystone

echo "* initializing database schema"
while ! keystone-manage db_sync; do
	echo "! database schema initialization failed; retrying in 5 seconds..."
	sleep 5
done

echo "* initializing service catalog"
runuser -u keystone -- keystone-manage bootstrap \
	--bootstrap-password ${KEYSTONE_ADMIN_PASSWORD} \
	--bootstrap-internal-url http://localhost:5000 \
	--bootstrap-public-url ${KEYSTONE_PUBLIC_URL:-http://localhost:5000} \
	--bootstrap-region-id ${KEYSTONE_REGION:-RegionOne}

echo "* generating self-signed SSL certificates"
SSL_CERT=/etc/pki/tls/certs/localhost.crt
SSL_KEY=/etc/pki/tls/private/localhost.key
if [ ! -f "$SSL_CERT" ] || [ ! -f "$SSL_KEY" ]; then
	install -d -m 755 $(dirname "$SSL_CERT") $(dirname "$SSL_KEY")
	openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
		-keyout "$SSL_KEY" -out "$SSL_CERT" \
		-subj "/CN=localhost"
fi

echo "* starting httpd"
exec /usr/sbin/httpd -DFOREGROUND
