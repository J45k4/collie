// Isolated loopback peers for the test suite. OpenSSL is independent of
// the application signaling and transport code under test.
import "qa-net.flex";
global qt_lib=0;
fn qt_fn(name){
    if !qt_lib{qt_lib=ffi_open("libssl.so.3");h_assert(qt_lib,"OpenSSL 3 required");}
    let f=ffi_symbol(qt_lib,name);h_assert(f,h_cat("Missing TLS symbol ",name));return f;
}
fn qt_ptr(name,a,b,c){return ffi_call(qt_fn(name),a,b,c,0,0,0);}
fn qt_int(name,a,b,c){return ffi_call_i32(qt_fn(name),a,b,c,0,0,0);}
fn qt_context(method){
    let ctx=qt_ptr("SSL_CTX_new",qt_ptr(method,0,0,0),0,0);h_assert(ctx,"Missing TLS context");return ctx;
}
fn qt_client(port,pin,cert){
    let fd=tcp_connect("127.0.0.1",h_int(port),4000);h_assert(fd>=0,"No loopback stream publisher");qn_timeout(fd,4);
    let ctx=qt_context("TLS_client_method");
    h_assert(qt_int("SSL_CTX_load_verify_locations",ctx,cert,0)==1,"Cannot load fixture certificate");
    qt_ptr("SSL_CTX_set_verify",ctx,1,0);
    let ssl=qt_ptr("SSL_new",ctx,0,0);qt_ptr("SSL_CTX_free",ctx,0,0);
    h_assert(ssl && qt_int("SSL_set_fd",ssl,fd,0)==1 && qt_int("SSL_connect",ssl,0,0)==1,"Loopback TLS failed");
    let peer=qt_ptr("SSL_get1_peer_certificate",ssl,0,0);let digest=h_take(64);let size=h_take(8);
    h_assert(peer && ffi_call_i32(qt_fn("X509_digest"),peer,qt_ptr("EVP_sha256",0,0,0),digest,size,0,0)==1 && (load64(size)&0xffffffff)==32 && h_equal(h_hex(digest,32),pin),"Certificate pin mismatch");
    qt_ptr("X509_free",peer,0,0);return ssl;
}
fn qt_close(ssl){
    let fd=qt_int("SSL_get_fd",ssl,0,0);qt_ptr("SSL_free",ssl,0,0);h_close(fd);
}
fn qt_write(ssl,p,n){
    let i=0;while i<n{
        let sent=qt_int("SSL_write",ssl,p+i,n-i);if sent<=0{return 0;}i=i+sent;
    }
    return 1;
}
fn qt_read(ssl,p,n){
    let i=0;while i<n{let got=qt_int("SSL_read",ssl,p+i,n-i);if got<=0{return 0;}i=i+got;}return 1;
}
fn qt_text(ssl,s){return qt_write(ssl,s,h_len(s));}
