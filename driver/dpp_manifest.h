//===-- driver/dpp_manifest.h - D++ package manifest validation -*- C++ -*-===//
//
// Part of the dlangplus project. See LICENSE for details.
//
//===----------------------------------------------------------------------===//

#pragma once

#include <string>
#include <vector>

namespace dpp {

struct PackageManifest
{
    std::string path;      // absolute or as passed path to dpp.toml
    std::string directory; // directory containing dpp.toml
    std::string name;
    std::string version;
    std::string target;
    std::vector<std::string> capabilities;
    // Ordered dependency name -> semantic-version requirement.
    std::vector<std::pair<std::string, std::string>> dependencies;

    bool hasCapability(const std::string &capability) const;
    bool hasNoGC() const { return hasCapability("no-gc"); }
    bool needsUseGC() const { return hasCapability("needs-usegc"); }
    bool needsRTTI() const { return hasCapability("needs-rtti"); }
    bool needsExceptions() const { return hasCapability("needs-exceptions"); }
    bool needsIO() const { return hasCapability("needs-io"); }
};

struct ManifestOptions
{
    bool exceptionsEnabled = true;
    bool rttiEnabled = true;
    // Empty means auto-detect `dpp.lock` next to the manifest; non-empty
    // requires that exact lockfile to exist (or names the output when
    // `writeLockfile` is true).
    std::string lockfilePath;
    // Generate/update the lockfile from the validated vendored dependency
    // manifests instead of only validating an existing lockfile.
    bool writeLockfile = false;
};

// Parse and validate a single `dpp.toml` (schema, semver requirements,
// capability tags) without resolving dependencies.
bool parseManifestFile(const std::string &path,
                       PackageManifest &out,
                       std::vector<std::string> &errors);

// Parse, validate and check a package manifest, its vendored dependencies
// (`vendor/<name>/dpp.toml` or `deps/<name>/dpp.toml`), capability
// propagation and the optional lockfile.
bool loadAndValidatePackage(const std::string &manifestPath,
                            const ManifestOptions &options,
                            PackageManifest &root,
                            std::vector<std::string> &errors);

// Validate only a `dpp.lock` file's syntax and return resolved entries.
bool parseLockfile(const std::string &path,
                   std::vector<std::pair<std::string, std::string>> &resolved,
                   std::vector<std::string> &errors);

} // namespace dpp
