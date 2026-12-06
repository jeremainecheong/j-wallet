#!/usr/bin/env bash
# Generates Ruby messages and gRPC stubs into ruby/gems/jwallet-proto/lib with
# the protoc bundled in the grpc-tools gem, so no Buf Schema Registry access is
# needed. The output is committed; CI fails if it is out of date.
# Usage (from anywhere): proto/generate.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
gem_dir="${root}/ruby/gems/jwallet-proto"
out="${gem_dir}/lib"

find "${out}/jwallet" -name '*_pb.rb' -delete 2>/dev/null || true
cd "${root}/proto"
# shellcheck disable=SC2046
BUNDLE_GEMFILE="${gem_dir}/Gemfile" bundle exec grpc_tools_ruby_protoc \
  -I . --ruby_out="${out}" --grpc_out="${out}" $(find jwallet -name '*.proto' | sort)
echo "generated Ruby code in ${out}"
