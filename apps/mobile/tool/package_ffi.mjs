#!/usr/bin/env node
import { createHash } from 'node:crypto';
import {
  chmodSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const MOBILE_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REPO_ROOT = path.resolve(MOBILE_ROOT, '..', '..');
const MANIFEST_PATH = path.join(REPO_ROOT, 'crates', 'Cargo.toml');
const DIST_ROOT = path.join(MOBILE_ROOT, 'dist', 'ffi');

function argValue(name, fallback) {
  const index = process.argv.indexOf(name);
  return index >= 0 && process.argv[index + 1] ? process.argv[index + 1] : fallback;
}

const platform = argValue('--platform', 'windows');
const targetDir =
  process.env.GELV_FFI_TARGET_DIR ||
  path.join(os.tmpdir(), 'gelv-ffi-target');

function run(command, args, options = {}) {
  const result = spawnSync(command, args, {
    cwd: REPO_ROOT,
    env: { ...process.env, CARGO_TARGET_DIR: targetDir, ...options.env },
    stdio: 'inherit',
  });
  if (result.error) {
    throw result.error;
  }
  if (result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed with exit code ${result.status}`);
  }
}

function digest(file) {
  return createHash('sha256').update(readFileSync(file)).digest('hex');
}

function copyArtifact(source, destination) {
  mkdirSync(path.dirname(destination), { recursive: true });
  copyFileSync(source, destination);
  if (!source.endsWith('.dll')) {
    chmodSync(destination, 0o755);
  }
}

function writeManifest(outputDir, data) {
  const manifest = {
    schema_version: '1.0.0',
    built_at: new Date().toISOString(),
    source_crate: 'metre-ffi',
    cargo_target_dir: targetDir,
    ...data,
  };
  writeFileSync(
    path.join(outputDir, 'manifest.json'),
    `${JSON.stringify(manifest, null, 2)}\n`,
    'utf8',
  );
  console.log(`manifest: ${path.join(outputDir, 'manifest.json')}`);
}

function packageWindows() {
  if (process.platform !== 'win32') {
    throw new Error('Windows x64 DLL packaging must run on Windows.');
  }
  run('cargo', [
    'build',
    '--manifest-path',
    MANIFEST_PATH,
    '-p',
    'metre-ffi',
    '--release',
  ]);
  const source = path.join(targetDir, 'release', 'metre_ffi.dll');
  if (!existsSync(source)) {
    throw new Error(`Expected DLL was not produced: ${source}`);
  }
  const runnerTarget = path.join(MOBILE_ROOT, 'windows', 'runner', 'metre_ffi.dll');
  const distDir = path.join(DIST_ROOT, 'windows-x64');
  const distTarget = path.join(distDir, 'metre_ffi.dll');
  copyArtifact(source, runnerTarget);
  copyArtifact(source, distTarget);
  const generatedBuildTarget = path.join(
    MOBILE_ROOT,
    'build',
    'windows',
    'x64',
    'runner',
    'Release',
    'metre_ffi.dll',
  );
  if (existsSync(path.dirname(generatedBuildTarget))) {
    copyArtifact(source, generatedBuildTarget);
  }
  const sha256 = digest(distTarget);
  writeManifest(distDir, {
    platform: 'windows-x64',
    library: 'metre_ffi.dll',
    sha256,
    size_bytes: statSync(distTarget).size,
    runner_copy: path.relative(REPO_ROOT, runnerTarget).replaceAll('\\', '/'),
  });
  console.log(`windows-x64 DLL ready: sha256:${sha256}`);
}

function packageAndroid() {
  const ndk = process.env.ANDROID_NDK_HOME || process.env.ANDROID_NDK_ROOT;
  if (!ndk) {
    throw new Error(
      'ANDROID_NDK_HOME/ANDROID_NDK_ROOT 未设置。请在 CI Android 任务中安装 NDK 与 rust target aarch64-linux-android 后重新运行。',
    );
  }
  const target = 'aarch64-linux-android';
  const clang = path.join(ndk, 'toolchains', 'llvm', 'prebuilt', 'linux-x86_64', 'bin', 'aarch64-linux-android24-clang');
  if (!existsSync(clang)) {
    throw new Error(`Android NDK linker not found: ${clang}`);
  }
  run('cargo', [
    'build',
    '--manifest-path',
    MANIFEST_PATH,
    '-p',
    'metre-ffi',
    '--release',
    '--target',
    target,
  ], {
    env: {
      CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER: clang,
      CC_aarch64_linux_android: clang,
      AR_aarch64_linux_android: path.join(path.dirname(clang), 'llvm-ar'),
    },
  });
  const source = path.join(targetDir, target, 'release', 'libmetre_ffi.so');
  const distDir = path.join(DIST_ROOT, 'android-arm64');
  const targetFile = path.join(distDir, 'libmetre_ffi.so');
  copyArtifact(source, targetFile);
  const sha256 = digest(targetFile);
  writeManifest(distDir, {
    platform: 'android-arm64',
    library: 'libmetre_ffi.so',
    sha256,
    size_bytes: statSync(targetFile).size,
  });
  console.log(`android-arm64 library ready: sha256:${sha256}`);
}

function packageIos() {
  if (process.platform !== 'darwin') {
    throw new Error(
      'iOS arm64 xcframework 构建必须在 macOS + Xcode CI 任务中执行。',
    );
  }
  const target = 'aarch64-apple-ios';
  run('cargo', [
    'build',
    '--manifest-path',
    MANIFEST_PATH,
    '-p',
    'metre-ffi',
    '--release',
    '--target',
    target,
  ]);
  const source = path.join(targetDir, target, 'release', 'libmetre_ffi.dylib');
  if (!existsSync(source)) {
    throw new Error(`Expected iOS dynamic library was not produced: ${source}`);
  }
  const distDir = path.join(DIST_ROOT, 'ios-arm64');
  mkdirSync(distDir, { recursive: true });
  const framework = path.join(distDir, 'MetreFFI.xcframework');
  run('xcodebuild', [
    '-create-xcframework',
    '-library',
    source,
    '-output',
    framework,
  ]);
  writeManifest(distDir, {
    platform: 'ios-arm64',
    xcframework: 'MetreFFI.xcframework',
    source_library: path.relative(DIST_ROOT, source).replaceAll('\\', '/'),
    source_sha256: digest(source),
  });
  console.log(`ios-arm64 xcframework ready: ${framework}`);
}

try {
  switch (platform) {
    case 'windows':
      packageWindows();
      break;
    case 'android':
      packageAndroid();
      break;
    case 'ios':
      packageIos();
      break;
    default:
      throw new Error(`Unknown platform "${platform}". Use windows|android|ios.`);
  }
} catch (error) {
  console.error(`[package_ffi] ${error.message}`);
  process.exit(1);
}
