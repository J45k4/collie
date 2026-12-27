These are the RFC 6455 codec and HTTP Upgrade helpers from Flexscript
`c6346d2ffeb88fc510d09417466eb626a4feb9d6`, with the TLS and Unicode
imports pointed at Collie's pinned SDK. No Git history or network is needed
to compile Collie. Switch to the SDK imports once the pin includes this
module. Collie drives TLS asynchronously, so the synchronous stream adapter
is only used by the separate latency experiment.
