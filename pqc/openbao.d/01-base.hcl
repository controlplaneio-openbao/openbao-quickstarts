storage "raft" {
  path    = "/openbao/data"
  node_id = "pqc-node-1"
}

api_addr     = "https://openbao:8200"
cluster_addr = "https://openbao:8201"
ui           = true

# Show initialization in stdout
audit "file" "stdout" {
  description = "Audit log to stdout"
  options {
    file_path = "stdout"
  }
}
