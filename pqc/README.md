# Post-Quantum Cryptography (PQC)

OpenBao 2.7 adds support for post-quantum cryptography. This example shows two of those features:

- **PQC TLS listener** - The listener accepts only TLS 1.3 connections that use an [ML-KEM](https://csrc.nist.gov/pubs/fips/203/final) (FIPS 203) key exchange. Classical key exchanges such as X25519 are rejected. The server certificate is signed with [ML-DSA](https://csrc.nist.gov/pubs/fips/204/final) (FIPS 204).
- **PQC PKI** - The [PKI secrets engine](https://openbao.org/docs/secrets/pki/) runs an ML-DSA-65 root CA, which issues ML-DSA leaf certificates.

Unlike most of the other examples, OpenBao does not run in dev mode here. It is set up declaratively by the files in [`openbao.d`](openbao.d):

| File | Purpose |
|---|---|
| `01-base.hcl` | Configures Raft storage, addresses and an audit log to stdout |
| `02-seal.hcl` | Configures a static seal, so OpenBao initializes and unseals itself |
| `03-listeners.hcl` | Configures a PQC-only TLS listener |
| `04-init-pki.hcl` | `initialize` block that mounts PKI, creates the ML-DSA root CA and a role |
| `05-init-admin.hcl` | `initialize` block that creates an `admin` userpass user |

1. [Start the Example](#start-the-example)
1. [Log In](#log-in)
1. [Verify the PQC Handshake](#verify-the-pqc-handshake)
1. [Issue an ML-DSA Certificate](#issue-an-ml-dsa-certificate)
1. [Switch to the OpenBao-Issued Certificate](#switch-to-the-openbao-issued-certificate)
1. [Fetch the Chain and CRL over HTTP](#fetch-the-chain-and-crl-over-http)
1. [Re-Verify the Handshake](#re-verify-the-handshake)
1. [Stop the Example](#stop-the-example)

# Start the Example
1.  The example can be started as shown below.
    ```bash
    make up
    ```

    Once this completes there will be three containers running:
    - **openbao** - The OpenBao server. On first start it generates a static seal key and a self-signed ML-DSA-65 bootstrap certificate (see [`openbao-start.sh`](openbao-start.sh)). It uses that certificate until it is replaced with one issued by OpenBao.
    - **nginx** - Publishes OpenBao's CA certificate, chain and CRL over plain HTTP at `http://nginx/...`. These are the addresses that OpenBao writes into the certificates it issues.
    - **client** - The container used to configure and test OpenBao. It shares the TLS directory with the server at `/tls`.

# Log In
1.  Exec into the client container
    ```bash
    make exec-client
    ```

1.  Check the status of OpenBao. It is already initialized and unsealed.
    ```bash
    bao status
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Key                      Value
    ---                      -----
    Seal Type                static
    Recovery Seal Type       shamir
    Initialized              true
    Sealed                   false
    Total Recovery Shares    0
    Threshold                0
    Version                  2.7.3
    Commit Date              2026-11-19T20:06:41Z
    Storage Type             raft
    Cluster Name             vault-cluster-21326193
    Cluster ID               3a831358-2679-c49b-f2bc-e7da5074a26b
    HA Enabled               true
    HA Cluster               https://openbao:8201
    HA Mode                  active
    Active Since             2026-12-15T05:56:50.011845858Z
    Raft Committed Index     67
    Raft Applied Index       67</pre>
    </details>

1.  There is no root token. Log in as the `admin` user that was created by `05-init-admin.hcl`.
    ```bash
    bao login -method=userpass username=admin password=student
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Success! You are now authenticated. The token information displayed below is
    already stored in the token helper. You do NOT need to run "bao login" again.
    Future OpenBao requests will automatically use this token.

    Key                    Value
    ---                    -----
    token                  s.XXXX
    token_accessor         XXXX
    token_duration         768h
    token_renewable        true
    token_policies         ["admin" "default"]
    identity_policies      []
    policies               ["admin" "default"]
    token_meta_username    admin</pre>
    </details>

# Verify the PQC Handshake
1.  Connect to the listener and check the signature algorithm and key exchange group. The peer signature type is `mldsa65`, and the negotiated group is `X25519MLKEM768`.
    ```bash
    openssl s_client -connect openbao:8200 -CAfile /tls/ca.pem </dev/null 2>/dev/null \
      | grep -E 'Peer signature type|Negotiated TLS1.3 group|Verification'
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Peer signature type: mldsa65
    Negotiated TLS1.3 group: X25519MLKEM768
    Verification: OK</pre>
    </details>

1.  Classical key exchanges and older TLS versions are rejected. Both of these commands fail.
    ```bash
    openssl s_client -connect openbao:8200 -CAfile /tls/ca.pem -groups X25519 > /dev/null
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Connecting to 172.18.0.2
    285B0C027D740000:error:0A000410:SSL routines:ssl3_read_bytes:ssl/tls alert handshake failure:ssl/record/rec_layer_s3.c:918:SSL alert number 40</pre>
    </details>

    ```bash
    openssl s_client -connect openbao:8200 -CAfile /tls/ca.pem -tls1_2 > /dev/null
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Connecting to 172.18.0.2
    280BA9D4F27B0000:error:0A00042E:SSL routines:ssl3_read_bytes:tlsv1 alert protocol version:ssl/record/rec_layer_s3.c:918:SSL alert number 70</pre>
    </details>

# Issue an ML-DSA Certificate
1.  The PKI secrets engine was mounted by `04-init-pki.hcl`. Check that you can see it.
    ```bash
    bao secrets list
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Path          Type         Accessor              Description
    ----          ----         --------              -----------
    cubbyhole/    cubbyhole    cubbyhole_90e3082a    per-token private secret storage
    identity/     identity     identity_f9d3e3e7     identity store
    pki/          pki          pki_4caf12e6          n/a
    sys/          system       system_20874085       system endpoints used for control, policy and debugging</pre>
    </details>


1.  Check that the root CA uses ML-DSA.
    ```bash
    bao read -field=certificate pki/cert/ca > /tmp/ca.pem
    openssl x509 -in /tmp/ca.pem -noout -subject -text | grep -E 'subject=|Public Key Algorithm'
    ```
    <details>
    <summary>Sample output</summary>
    <pre>subject=CN=OpenBao PQC Demo Root CA
                Public Key Algorithm: ML-DSA-65</pre>
    </details>

1.  Issue a server certificate for OpenBao from the `openbao-server` role.
    ```bash
    bao write -format=json pki/issue/openbao-server common_name=openbao alt_names=localhost ip_sans=127.0.0.1 > /tmp/issue.json
    jq -r .data.certificate /tmp/issue.json > /tmp/server.pem
    jq -r .data.private_key /tmp/issue.json > /tmp/server-key.pem
    ```

# Switch to the OpenBao-Issued Certificate
1.  Replace the bootstrap certificate in the shared TLS directory with the certificate issued by OpenBao, and replace the CA as well.
    ```bash
    cp /tmp/server.pem /tmp/server-key.pem /tls/
    cp /tmp/ca.pem /tls/ca.pem
    ```

1.  Exit the client container. Then make OpenBao reload its certificate (`SIGHUP`), and make nginx reload the CA it uses to verify OpenBao.
    ```bash
    exit
    make reload-openbao
    ```
    <details>
    <summary>Sample output</summary>
    <pre>docker kill -s HUP openbao
    openbao
    docker exec nginx nginx -s reload
    2026/12/15 12:45:54 [notice] 37#37: signal process started</pre>
    </details>

1.  Exec into the client container again
    ```bash
    make exec-client
    ```

1.  Check the status of OpenBao. The client will trust the new CA.
    ```bash
    bao status
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Key                      Value
    ---                      -----
    Seal Type                static
    Recovery Seal Type       shamir
    Initialized              true
    Sealed                   false
    Total Recovery Shares    0
    Threshold                0
    Version                  2.7.3
    Commit Date              2026-11-19T20:06:41Z
    Storage Type             raft
    Cluster Name             vault-cluster-21326193
    Cluster ID               3a831358-2679-c49b-f2bc-e7da5074a26b
    HA Enabled               true
    HA Cluster               https://openbao:8201
    HA Mode                  active
    Active Since             2026-12-15T05:56:50.011845858Z
    Raft Committed Index     77
    Raft Applied Index       77</pre>
    </details>


# Fetch the Chain and CRL over HTTP
1.  `04-init-pki.hcl` sets the PKI engine's published URLs to the nginx container. Check that the issued certificate points there.
    ```bash
    openssl x509 -in /tmp/server.pem -noout -ext authorityInfoAccess,crlDistributionPoints
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Authority Information Access:
    CA Issuers - URI:http://nginx/ca
X509v3 CRL Distribution Points:
    Full Name:
      URI:http://nginx/crl</pre>
    </details>

1.  Retrieve the CA chain and CRL. nginx serves the CA chain and the CRL over plain HTTP as per [RFC5280](https://www.rfc-editor.org/info/rfc5280/#section-4.2.1.13). It forwards these requests to OpenBao.
    ```bash
    curl -s http://nginx/ca_chain
    ```
    <details>
    <summary>Sample output</summary>
    <pre>-----BEGIN CERTIFICATE-----
    ...
    -----END CERTIFICATE-----</pre>
    </details>

    ```bash
    curl -s http://nginx/crl | openssl crl -inform DER -noout -text
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Certificate Revocation List (CRL):
            Version 2 (0x1)
            Signature Algorithm: ML-DSA-65
            Issuer: CN=OpenBao PQC Demo Root CA
            Last Update: Dec 15 00:17:04 2026 GMT
            Next Update: Dec 18 00:17:04 2026 GMT
            CRL extensions:
                X509v3 Authority Key Identifier:
                    56:B1:8E:B7:30:D9:40:D0:A7:F3:87:F0:C9:DD:27:E2:81:87:8E:5D
                X509v3 CRL Number:
                    1
    No Revoked Certificates.
        Signature Algorithm: ML-DSA-65
        Signature Value:
            ...</pre>
    </details>

1.  Use the published CA and CRL to verify the issued certificate.
    ```bash
    curl -s -o /tmp/crl.pem http://nginx/crl.pem
    openssl verify -crl_check -CAfile /tmp/ca.pem -CRLfile /tmp/crl.pem /tmp/server.pem
    ```
    <details>
    <summary>Sample output</summary>
    <pre>/tmp/server.pem: OK</pre>
    </details>

1.  Only these endpoints are published via nginx. Everything else, such as the rest of the OpenBao API, returns 404.
    ```bash
    curl -s -o /dev/null -w '%{http_code}\n' http://nginx/v1/sys/health
    ```
    <details>
    <summary>Sample output</summary>
    <pre>404</pre>
    </details>

# Re-Verify the PQC Handshake
1.  The listener now presents the certificate issued by OpenBao. The handshake still uses ML-DSA and ML-KEM.
    ```bash
    openssl s_client -connect openbao:8200 -CAfile /tls/ca.pem </dev/null 2>/dev/null \
      | grep -E 'subject=|issuer=|Peer signature type|Negotiated TLS1.3 group|Verification'
    ```
    <details>
    <summary>Sample output</summary>
    <pre>subject=CN=openbao
    issuer=CN=OpenBao PQC Demo Root CA
    Peer signature type: mldsa65
    Negotiated TLS1.3 group: X25519MLKEM768
    Verification: OK</pre>
    </details>

1.  Classical key exchanges and older TLS versions are rejected as before.Both of these commands fail.
    ```bash
    openssl s_client -connect openbao:8200 -CAfile /tls/ca.pem -groups X25519 > /dev/null
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Connecting to 172.18.0.2
    285B0C027D740000:error:0A000410:SSL routines:ssl3_read_bytes:ssl/tls alert handshake failure:ssl/record/rec_layer_s3.c:918:SSL alert number 40</pre>
    </details>

    ```bash
    openssl s_client -connect openbao:8200 -CAfile /tls/ca.pem -tls1_2 > /dev/null
    ```
    <details>
    <summary>Sample output</summary>
    <pre>Connecting to 172.18.0.2
    280BA9D4F27B0000:error:0A00042E:SSL routines:ssl3_read_bytes:tlsv1 alert protocol version:ssl/record/rec_layer_s3.c:918:SSL alert number 70</pre>
    </details>

# Stop the Example
1.  Exit the client container and stop the example using the commands below. This removes all volumes, including the storage, seal key and certificates, so the next `make up` starts from scratch.
    ```bash
    exit
    make down
    ```
