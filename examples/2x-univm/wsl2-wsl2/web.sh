#!/bin/sh
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq nginx
echo "hello from $(uname -n)" > /var/www/html/index.html
