// Set 16 MiB default PE stack reserve on Windows MSVC for `plan_b_server.exe`
// so TensorRT FP16 (`nvinfer` / `onnxruntime`) C++ frames + multi-ply `FlatBattleState`
// search frames never overflow the 1 MiB Windows default main-thread stack.
fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc") {
        println!("cargo:rustc-link-arg-bin=plan_b_server=/STACK:16777216");
    }
}
