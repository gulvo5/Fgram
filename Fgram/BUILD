load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "FgramCore",
    module_name = "FgramCore",
    srcs = glob(["FgramCore/Sources/**/*.swift"]),
    copts = [
        "-warnings-as-errors",
    ],
    visibility = ["//visibility:public"],
)

swift_library(
    name = "FgramPluginEngine",
    module_name = "FgramPluginEngine",
    srcs = glob(["FgramPluginEngine/Sources/**/*.swift"]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        ":FgramCore",
    ],
    sdk_frameworks = [
        "JavaScriptCore",
    ],
    visibility = ["//visibility:public"],
)

swift_library(
    name = "FgramUI",
    module_name = "FgramUI",
    srcs = glob(["FgramUI/Sources/**/*.swift"]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        ":FgramCore",
        ":FgramPluginEngine",
        "//submodules/AsyncDisplayKit:AsyncDisplayKit",
        "//submodules/Display:Display",
        "//submodules/SSignalKit/SwiftSignalKit:SwiftSignalKit",
    ],
    sdk_frameworks = [
        "UIKit",
    ],
    visibility = ["//visibility:public"],
)
