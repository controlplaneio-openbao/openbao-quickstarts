#!/bin/sh
# Prepares the seal key and bootstrap TLS certificate on first start, then
# runs OpenBao with the configuration in /openbao/config.
set -e

mkdir -p /openbao/data /openbao/runtime /openbao/tls

# Static seal key referenced by 02-seal.hcl.
if [ ! -f /openbao/runtime/seal.key ]; then
    openssl rand -out /openbao/runtime/seal.key 32
fi

# Self-signed ML-DSA-65 bootstrap certificate used by 03-listeners.hcl until it
# is replaced by a certificate issued from OpenBao's own PKI engine. As it is
# self-signed, it also serves as the CA.
if [ ! -f /openbao/tls/server.pem ]; then
    openssl genpkey -algorithm ML-DSA-65 \
        -provparam ml-dsa.output_formats=seed-only \
        -out /openbao/tls/server-key.pem
    openssl req -x509 -key /openbao/tls/server-key.pem \
        -out /openbao/tls/server.pem -days 3650 \
        -subj "/CN=OpenBao PQC Demo Bootstrap" \
        -addext "subjectAltName=DNS:localhost,DNS:openbao,IP:127.0.0.1" \
        -addext "authorityKeyIdentifier=keyid"
    cp /openbao/tls/server.pem /openbao/tls/ca.pem
fi

exec bao server -config /openbao/config
