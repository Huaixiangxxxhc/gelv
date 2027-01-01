# FFI 平台库打包

本目录脚本把共享核心 `metre-ffi` 产物整理到 `dist/ffi/<platform>/` 并生成 SHA-256 清单。Cargo target 默认放在系统临时目录下的 `gelv-ffi-target`（可用 `GELV_FFI_TARGET_DIR` 覆盖）。

## Windows x64（本机可执行）

```powershell
cd apps/mobile
node tool/package_ffi.mjs --platform windows
```

脚本执行：

1. `cargo build --manifest-path ../../crates/Cargo.toml -p metre-ffi --release`
2. 复制 `metre_ffi.dll` 到 `windows/runner/metre_ffi.dll`（供 Windows CMake 安装到 `.exe` 同目录）
3. 复制到 `dist/ffi/windows-x64/metre_ffi.dll`
4. 生成 `dist/ffi/windows-x64/manifest.json`，记录 SHA-256 与大小

运行时搜索顺序：`--dart-define=GELV_FFI_LIB=<path>` → 可执行文件同目录 `metre_ffi.dll` → 当前目录 `metre_ffi.dll`。两者都缺失或加载失败时生产适配器失败关闭。

## Android arm64（CI Linux + NDK）

环境需要：

- Rust target：`rustup target add aarch64-linux-android`
- Android NDK（设置 `ANDROID_NDK_HOME`）
- NDK 中的 `aarch64-linux-android24-clang` 与 `llvm-ar`

```bash
cd apps/mobile
node tool/package_ffi.mjs --platform android
```

产物：`dist/ffi/android-arm64/libmetre_ffi.so` + `manifest.json`。Flutter Android 运行时按 `libmetre_ffi.so` 加载。

## iOS arm64（CI macOS + Xcode）

环境需要：

- Rust target：`rustup target add aarch64-apple-ios`
- macOS、Xcode 与 `xcodebuild`

```bash
cd apps/mobile
node tool/package_ffi.mjs --platform ios
```

产物：`dist/ffi/ios-arm64/MetreFFI.xcframework` + `manifest.json`。iOS 运行时约定使用 `DynamicLibrary.process()`，由宿主静态链接/嵌入核心库。

> 当前开发机为 Windows，缺 Android NDK 与 macOS/Xcode，因此 Android/iOS 产物未在本机生成；必须由 CI 平台矩阵执行上述命令并上传产物。
