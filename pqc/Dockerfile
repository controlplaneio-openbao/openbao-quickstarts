FROM openbao/openbao:latest as openbao

USER root

RUN apk --no-cache update \
    && apk --no-cache add \
    curl \
    jq \
    openssl

COPY openbao-start.sh /usr/local/bin/openbao-start.sh
RUN chmod 755 /usr/local/bin/openbao-start.sh
