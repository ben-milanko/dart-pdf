# iOS ONNX Runtime inputs

The Flutter ONNX plugin uses the 1.15.1 C ABI through FFI. Keep the Dart
package and other platforms unchanged. CocoaPods resolves the same pod names
and versions to these iOS-only definitions instead of the retired Azure URLs.

- `onnxruntime-c.podspec.json` verifies the SHA-256 of Microsoft's immutable
  [NuGet package](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.15.1)
  before extracting its iOS device and simulator XCFramework. Headers match the
  original CocoaPods distribution. The static binaries are a separate Microsoft
  build, so run the iOS native smoke tests when changing this source or version.
- The small `onnxruntime-objc` wrapper matches Microsoft's
  [v1.15.1 commit](https://github.com/microsoft/onnxruntime/tree/baeece44ba075009c6bfe95891a8c1b3d4571cb3/objectivec).
  The MIT license is included and upstream test sources are not shipped.

On an upgrade, pin the Microsoft package version and digest, update the wrapper
and lockfile together, and run clean CocoaPods resolution plus device/simulator
linking and OCR. A build from an empty cache should not require a signed URL,
environment secret, or prior release artifact.
