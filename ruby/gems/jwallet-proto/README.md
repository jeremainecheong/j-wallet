# jwallet-proto

Ruby messages and gRPC stubs generated from `proto/` by `make proto` (which runs `proto/generate.sh`).
The generated files are committed so the Ruby services build without a code generator; CI regenerates
them and fails if they differ from what is committed. Never edit them by hand.

`lib/jwallet_proto.rb` requires every generated file.
