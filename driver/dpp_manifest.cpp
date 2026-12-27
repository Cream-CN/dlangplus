//===-- driver/dpp_manifest.cpp - D++ package manifest validation ---------===//
//
// Part of the dlangplus project. See LICENSE for details.
//
//===----------------------------------------------------------------------===//

#include "dpp_manifest.h"
#include "llvm/Support/FileSystem.h"
#include "llvm/Support/Path.h"

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <fstream>
#include <map>
#include <set>
#include <sstream>

namespace dpp {

namespace {

static std::string trim(const std::string &s)
{
    size_t begin = 0;
    while (begin < s.size() && std::isspace(static_cast<unsigned char>(s[begin])))
        ++begin;
    size_t end = s.size();
    while (end > begin && std::isspace(static_cast<unsigned char>(s[end - 1])))
        --end;
    return s.substr(begin, end - begin);
}

static bool isValidPackageName(const std::string &name)
{
    if (name.empty())
        return false;
    for (char c : name)
    {
        const auto u = static_cast<unsigned char>(c);
        if (!(std::isalnum(u) || c == '_' || c == '-' || c == '.'))
            return false;
    }
    return name.front() != '.' && name.back() != '.';
}

static std::string stripComment(const std::string &line)
{
    bool inString = false;
    bool escaped = false;
    for (size_t i = 0; i < line.size(); ++i)
    {
        const char c = line[i];
        if (inString)
        {
            if (escaped)
                escaped = false;
            else if (c == '\\')
                escaped = true;
            else if (c == '"')
                inString = false;
        }
        else if (c == '"')
            inString = true;
        else if (c == '#')
            return line.substr(0, i);
    }
    return line;
}

static bool parseQuotedString(const std::string &s, size_t &pos,
                              std::string &out, std::string &err)
{
    if (pos >= s.size() || s[pos] != '"')
    {
        err = "expected a double-quoted string";
        return false;
    }
    ++pos;
    out.clear();
    while (pos < s.size())
    {
        char c = s[pos++];
        if (c == '"')
            return true;
        if (c == '\\')
        {
            if (pos >= s.size())
            {
                err = "unterminated escape sequence in string";
                return false;
            }
            char e = s[pos++];
            switch (e)
            {
            case '"': out.push_back('"'); break;
            case '\\': out.push_back('\\'); break;
            case 'n': out.push_back('\n'); break;
            case 't': out.push_back('\t'); break;
            case 'r': out.push_back('\r'); break;
            default:
                err = std::string("unsupported escape sequence \\") + e;
                return false;
            }
        }
        else
            out.push_back(c);
    }
    err = "unterminated string";
    return false;
}

static void skipSpace(const std::string &s, size_t &pos)
{
    while (pos < s.size() && std::isspace(static_cast<unsigned char>(s[pos])))
        ++pos;
}

static bool parseStringArray(const std::string &s, size_t &pos,
                             std::vector<std::string> &out, std::string &err)
{
    skipSpace(s, pos);
    if (pos >= s.size() || s[pos] != '[')
    {
        err = "expected an array of strings";
        return false;
    }
    ++pos;
    out.clear();
    while (true)
    {
        skipSpace(s, pos);
        if (pos >= s.size())
        {
            err = "unterminated array";
            return false;
        }
        if (s[pos] == ']')
        {
            ++pos;
            return true;
        }
        std::string item;
        if (!parseQuotedString(s, pos, item, err))
            return false;
        out.push_back(item);
        skipSpace(s, pos);
        if (pos >= s.size())
        {
            err = "unterminated array";
            return false;
        }
        if (s[pos] == ',')
        {
            ++pos;
            continue;
        }
        if (s[pos] == ']')
        {
            ++pos;
            return true;
        }
        err = "expected `,` or `]` in string array";
        return false;
    }
}

struct RawManifest
{
    std::map<std::string, std::pair<std::string, int>> values;
    std::vector<std::pair<std::string, std::pair<std::string, int>>> dependencies;
};

static bool readFile(const std::string &path, std::string &content, std::string &err)
{
    std::ifstream in(path, std::ios::binary);
    if (!in)
    {
        err = "unable to open `" + path + "`";
        return false;
    }
    std::ostringstream ss;
    ss << in.rdbuf();
    content = ss.str();
    return true;
}

// Parse the small TOML subset used by D++ manifests. `allowedSections`
// controls which table headers are accepted.
static bool parseMiniToml(const std::string &path,
                          const std::set<std::string> &allowedSections,
                          bool lockfileMode,
                          RawManifest &raw,
                          std::vector<std::string> &errors)
{
    std::string content;
    std::string ioErr;
    if (!readFile(path, content, ioErr))
    {
        errors.push_back(ioErr);
        return false;
    }

    std::istringstream in(content);
    std::string rawLine;
    int lineNo = 0;
    std::string section;
    size_t errorsBefore = errors.size();

    while (std::getline(in, rawLine))
    {
        ++lineNo;
        std::string line = trim(stripComment(rawLine));
        while (!line.empty() && line.front() == '[' && line.find(']') == std::string::npos)
        {
            std::string more;
            if (!std::getline(in, more))
                break;
            ++lineNo;
            line += " " + trim(stripComment(more));
        }
        if (line.empty())
            continue;

        if (line.front() == '[')
        {
            if (line.back() != ']')
            {
                errors.push_back(path + ":" + std::to_string(lineNo) +
                                 ": invalid table header");
                continue;
            }
            section = trim(line.substr(1, line.size() - 2));
            if (!allowedSections.count(section))
            {
                errors.push_back(path + ":" + std::to_string(lineNo) +
                                 ": unknown or unsupported section `[" + section + "]`");
            }
            continue;
        }

        bool inString = false;
        bool escaped = false;
        size_t eq = std::string::npos;
        for (size_t i = 0; i < line.size(); ++i)
        {
            char c = line[i];
            if (inString)
            {
                if (escaped)
                    escaped = false;
                else if (c == '\\')
                    escaped = true;
                else if (c == '"')
                    inString = false;
            }
            else if (c == '"')
                inString = true;
            else if (c == '=' && eq == std::string::npos)
            {
                eq = i;
                break;
            }
        }
        if (eq == std::string::npos)
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": expected `key = value`");
            continue;
        }

        std::string key = trim(line.substr(0, eq));
        std::string value = trim(line.substr(eq + 1));
        if (key.empty())
        {
            errors.push_back(path + ":" + std::to_string(lineNo) + ": empty key");
            continue;
        }
        if (value.empty())
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": missing value for key `" + key + "`");
            continue;
        }
        if (!isValidPackageName(key))
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": invalid key `" + key + "`");
            continue;
        }

        std::string normalizedSection = section;
        if (!lockfileMode && section == "package")
            normalizedSection = "";

        if (lockfileMode)
        {
            if (normalizedSection != "resolved")
            {
                errors.push_back(path + ":" + std::to_string(lineNo) +
                                 ": lockfile entries must be in `[resolved]`");
                continue;
            }
            std::string str;
            std::string err;
            size_t pos = 0;
            if (!parseQuotedString(value, pos, str, err) || !trim(value.substr(pos)).empty())
            {
                errors.push_back(path + ":" + std::to_string(lineNo) +
                                 ": " + (err.empty() ? "unexpected trailing characters" : err));
                continue;
            }
            raw.dependencies.emplace_back(key, std::make_pair(str, lineNo));
            continue;
        }

        if (normalizedSection == "dependencies")
        {
            std::string str;
            std::string err;
            size_t pos = 0;
            if (!parseQuotedString(value, pos, str, err) || !trim(value.substr(pos)).empty())
            {
                errors.push_back(path + ":" + std::to_string(lineNo) +
                                 ": dependency `" + key + "`: " +
                                 (err.empty() ? "expected a string version requirement" : err));
                continue;
            }
            raw.dependencies.emplace_back(key, std::make_pair(str, lineNo));
            continue;
        }

        if (!normalizedSection.empty())
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": unsupported section `[" + section + "]`");
            continue;
        }

        if (key != "name" && key != "version" && key != "target" &&
            key != "capabilities")
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": unknown package field `" + key + "`");
            continue;
        }
        if (raw.values.count(key))
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": duplicate field `" + key + "`");
            continue;
        }

        if (key == "capabilities")
        {
            std::vector<std::string> caps;
            std::string err;
            size_t pos = 0;
            std::string joined = value;
            // Support a simple multi-line array by joining until `]`.
            while (joined.find(']') == std::string::npos)
            {
                std::string more;
                if (!std::getline(in, more))
                    break;
                ++lineNo;
                joined += " " + trim(stripComment(more));
            }
            if (!parseStringArray(joined, pos, caps, err) ||
                !trim(joined.substr(pos)).empty())
            {
                errors.push_back(path + ":" + std::to_string(lineNo) +
                                 ": invalid `capabilities`: " +
                                 (err.empty() ? "unexpected trailing characters" : err));
                continue;
            }
            std::string encoded;
            for (const auto &cap : caps)
            {
                if (!encoded.empty())
                    encoded += ",";
                encoded += cap;
            }
            raw.values[key] = {encoded, lineNo};
            continue;
        }

        std::string str;
        std::string err;
        size_t pos = 0;
        if (!parseQuotedString(value, pos, str, err) || !trim(value.substr(pos)).empty())
        {
            errors.push_back(path + ":" + std::to_string(lineNo) +
                             ": field `" + key + "`: " +
                             (err.empty() ? "expected a string value" : err));
            continue;
        }
        raw.values[key] = {str, lineNo};
    }

    return errors.size() == errorsBefore;
}

static std::vector<std::string> splitChar(const std::string &s, char sep)
{
    std::vector<std::string> parts;
    size_t start = 0;
    while (true)
    {
        size_t pos = s.find(sep, start);
        if (pos == std::string::npos)
        {
            parts.push_back(s.substr(start));
            break;
        }
        parts.push_back(s.substr(start, pos - start));
        start = pos + 1;
    }
    return parts;
}

static bool parseUintPart(const std::string &part, uint64_t &out)
{
    if (part.empty())
        return false;
    if (part.size() > 1 && part.front() == '0')
        return false;
    uint64_t value = 0;
    for (char c : part)
    {
        if (!std::isdigit(static_cast<unsigned char>(c)))
            return false;
        value = value * 10 + static_cast<uint64_t>(c - '0');
    }
    out = value;
    return true;
}

} // namespace

struct SemVer
{
    uint64_t major = 0;
    uint64_t minor = 0;
    uint64_t patch = 0;
    std::string prerelease;

    bool operator==(const SemVer &other) const
    {
        return major == other.major && minor == other.minor &&
               patch == other.patch && prerelease == other.prerelease;
    }
};

static bool parseSemVer(const std::string &input, SemVer &out, std::string &err)
{
    std::string s = trim(input);
    std::string build;
    size_t plus = s.find('+');
    if (plus != std::string::npos)
    {
        build = s.substr(plus + 1);
        s = s.substr(0, plus);
        if (build.empty())
        {
            err = "empty build metadata";
            return false;
        }
        for (auto part : splitChar(build, '.'))
        {
            if (part.empty())
            {
                err = "empty build metadata component";
                return false;
            }
            for (char c : part)
                if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '-'))
                {
                    err = "invalid build metadata `" + build + "`";
                    return false;
                }
        }
    }

    std::string pre;
    size_t dash = s.find('-');
    if (dash != std::string::npos)
    {
        pre = s.substr(dash + 1);
        s = s.substr(0, dash);
        if (pre.empty())
        {
            err = "empty pre-release identifier";
            return false;
        }
        for (auto part : splitChar(pre, '.'))
        {
            if (part.empty())
            {
                err = "empty pre-release identifier";
                return false;
            }
            for (char c : part)
                if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '-'))
                {
                    err = "invalid pre-release identifier `" + pre + "`";
                    return false;
                }
        }
    }

    auto parts = splitChar(s, '.');
    if (parts.size() != 3 || !parseUintPart(parts[0], out.major) ||
        !parseUintPart(parts[1], out.minor) || !parseUintPart(parts[2], out.patch))
    {
        err = "expected semantic version `MAJOR.MINOR.PATCH`";
        return false;
    }
    out.prerelease = pre;
    return true;
}

static int comparePrerelease(const std::string &a, const std::string &b)
{
    if (a == b)
        return 0;
    if (a.empty())
        return 1; // release > pre-release
    if (b.empty())
        return -1;
    auto pa = splitChar(a, '.');
    auto pb = splitChar(b, '.');
    size_t n = std::min(pa.size(), pb.size());
    for (size_t i = 0; i < n; ++i)
    {
        bool na = !pa[i].empty();
        bool nb = !pb[i].empty();
        for (char c : pa[i])
            na = na && std::isdigit(static_cast<unsigned char>(c));
        for (char c : pb[i])
            nb = nb && std::isdigit(static_cast<unsigned char>(c));
        if (na && nb)
        {
            uint64_t va = 0, vb = 0;
            parseUintPart(pa[i], va);
            parseUintPart(pb[i], vb);
            if (va != vb)
                return va < vb ? -1 : 1;
        }
        else if (na != nb)
            return na ? -1 : 1;
        else if (pa[i] != pb[i])
            return pa[i] < pb[i] ? -1 : 1;
    }
    if (pa.size() != pb.size())
        return pa.size() < pb.size() ? -1 : 1;
    return 0;
}

static int compareSemVer(const SemVer &a, const SemVer &b)
{
    if (a.major != b.major)
        return a.major < b.major ? -1 : 1;
    if (a.minor != b.minor)
        return a.minor < b.minor ? -1 : 1;
    if (a.patch != b.patch)
        return a.patch < b.patch ? -1 : 1;
    return comparePrerelease(a.prerelease, b.prerelease);
}

namespace {

enum class ReqOp { Any, Eq, Gt, Ge, Lt, Le, Caret, Tilde };

struct ReqPart
{
    ReqOp op;
    SemVer version;
};

static bool parseRequirement(const std::string &input,
                             std::vector<ReqPart> &out,
                             std::string &err)
{
    std::string s = trim(input);
    if (s.empty())
    {
        err = "empty version requirement";
        return false;
    }
    out.clear();
    if (s == "*")
    {
        out.push_back({ReqOp::Any, {}});
        return true;
    }
    for (auto &rawPart : splitChar(s, ','))
    {
        std::string part = trim(rawPart);
        if (part.empty())
        {
            err = "empty comparator in version requirement";
            return false;
        }
        ReqOp op = ReqOp::Eq;
        std::string versionStr = part;
        if (part.rfind(">=", 0) == 0) { op = ReqOp::Ge; versionStr = part.substr(2); }
        else if (part.rfind("<=", 0) == 0) { op = ReqOp::Le; versionStr = part.substr(2); }
        else if (part.rfind(">", 0) == 0) { op = ReqOp::Gt; versionStr = part.substr(1); }
        else if (part.rfind("<", 0) == 0) { op = ReqOp::Lt; versionStr = part.substr(1); }
        else if (part.rfind("=", 0) == 0) { op = ReqOp::Eq; versionStr = part.substr(1); }
        else if (part.rfind("^", 0) == 0) { op = ReqOp::Caret; versionStr = part.substr(1); }
        else if (part.rfind("~", 0) == 0) { op = ReqOp::Tilde; versionStr = part.substr(1); }
        versionStr = trim(versionStr);
        SemVer v;
        std::string verr;
        if (!parseSemVer(versionStr, v, verr))
        {
            err = "invalid version `" + versionStr + "` in requirement: " + verr;
            return false;
        }
        out.push_back({op, v});
    }
    return true;
}

static bool versionSatisfies(const SemVer &v, const std::vector<ReqPart> &req)
{
    for (const auto &part : req)
    {
        switch (part.op)
        {
        case ReqOp::Any: break;
        case ReqOp::Eq:
            if (compareSemVer(v, part.version) != 0) return false;
            break;
        case ReqOp::Gt:
            if (compareSemVer(v, part.version) <= 0) return false;
            break;
        case ReqOp::Ge:
            if (compareSemVer(v, part.version) < 0) return false;
            break;
        case ReqOp::Lt:
            if (compareSemVer(v, part.version) >= 0) return false;
            break;
        case ReqOp::Le:
            if (compareSemVer(v, part.version) > 0) return false;
            break;
        case ReqOp::Caret:
            if (part.version.major > 0)
            {
                if (v.major != part.version.major || compareSemVer(v, part.version) < 0)
                    return false;
            }
            else if (part.version.minor > 0)
            {
                if (v.major != 0 || v.minor != part.version.minor ||
                    compareSemVer(v, part.version) < 0)
                    return false;
            }
            else
            {
                if (v.major != 0 || v.minor != 0 || v.patch != part.version.patch ||
                    compareSemVer(v, part.version) < 0)
                    return false;
            }
            break;
        case ReqOp::Tilde:
            if (v.major != part.version.major || v.minor != part.version.minor ||
                compareSemVer(v, part.version) < 0)
                return false;
            break;
        }
    }
    return true;
}

static const char *const knownCapabilities[] = {
    "no-gc", "needs-usegc", "needs-rtti", "needs-exceptions", "needs-io"
};

static bool isKnownCapability(const std::string &cap)
{
    for (const char *known : knownCapabilities)
        if (cap == known)
            return true;
    return false;
}

static bool validateParsedManifest(const std::string &path,
                                   const RawManifest &raw,
                                   PackageManifest &out,
                                   std::vector<std::string> &errors)
{
    size_t before = errors.size();
    out = PackageManifest{};
    out.path = path;
    out.directory = std::string(llvm::sys::path::parent_path(path));

    auto require = [&](const std::string &key) -> const std::string *
    {
        auto it = raw.values.find(key);
        if (it == raw.values.end())
        {
            errors.push_back(path + ": missing required package field `" + key + "`");
            return nullptr;
        }
        return &it->second.first;
    };

    const std::string *name = require("name");
    const std::string *version = require("version");
    const std::string *target = require("target");
    const std::string *caps = require("capabilities");

    if (name)
    {
        if (!isValidPackageName(*name))
            errors.push_back(path + ": invalid package name `" + *name + "`");
        out.name = *name;
    }
    if (version)
    {
        SemVer parsed;
        std::string err;
        if (!parseSemVer(*version, parsed, err))
            errors.push_back(path + ": invalid package version `" + *version + "`: " + err);
        out.version = *version;
    }
    if (target)
    {
        if (target->empty())
            errors.push_back(path + ": `target` must not be empty");
        out.target = *target;
    }
    if (caps)
    {
        std::set<std::string> seen;
        if (!caps->empty())
        {
            for (auto &cap : splitChar(*caps, ','))
            {
                if (!isKnownCapability(cap))
                    errors.push_back(path + ": unknown capability `" + cap + "`");
                if (!seen.insert(cap).second)
                    errors.push_back(path + ": duplicate capability `" + cap + "`");
                out.capabilities.push_back(cap);
            }
        }
    }

    if (out.hasNoGC() && out.needsUseGC())
        errors.push_back(path + ": capabilities `no-gc` and `needs-usegc` are mutually exclusive");

    std::set<std::string> deps;
    for (const auto &dep : raw.dependencies)
    {
        const std::string &depName = dep.first;
        const std::string &reqStr = dep.second.first;
        if (!isValidPackageName(depName))
        {
            errors.push_back(path + ":" + std::to_string(dep.second.second) +
                             ": invalid dependency name `" + depName + "`");
            continue;
        }
        if (!deps.insert(depName).second)
        {
            errors.push_back(path + ":" + std::to_string(dep.second.second) +
                             ": duplicate dependency `" + depName + "`");
            continue;
        }
        std::vector<ReqPart> req;
        std::string err;
        if (!parseRequirement(reqStr, req, err))
        {
            errors.push_back(path + ":" + std::to_string(dep.second.second) +
                             ": dependency `" + depName + "`: " + err);
            continue;
        }
        out.dependencies.emplace_back(depName, reqStr);
    }
    return errors.size() == before;
}

static void validateCapabilityAgainstOptions(const PackageManifest &m,
                                             const ManifestOptions &options,
                                             std::vector<std::string> &errors)
{
    if (m.needsExceptions() && !options.exceptionsEnabled)
        errors.push_back(m.path + ": package `" + m.name +
                         "` declares `needs-exceptions`, but exceptions are disabled");
    if (m.needsRTTI() && !options.rttiEnabled)
        errors.push_back(m.path + ": package `" + m.name +
                         "` declares `needs-rtti`, but RTTI is disabled");
}

static bool findVendoredManifest(const std::string &baseDir,
                                 const std::string &depName,
                                 std::string &out)
{
    for (const char *subdir : {"vendor", "deps"})
    {
        std::string candidate = baseDir;
        if (!candidate.empty() && candidate.back() != '/')
            candidate += '/';
        candidate += subdir;
        candidate += '/';
        candidate += depName;
        candidate += "/dpp.toml";
        if (llvm::sys::fs::exists(candidate))
        {
            out = candidate;
            return true;
        }
    }
    return false;
}

struct LockEntry
{
    std::string version;
    int line = 0;
};

static bool parseLockfileImpl(const std::string &path,
                              std::map<std::string, LockEntry> &entries,
                              std::vector<std::string> &errors)
{
    RawManifest raw;
    std::set<std::string> sections = {"resolved"};
    if (!parseMiniToml(path, sections, true, raw, errors))
        return false;
    size_t before = errors.size();
    entries.clear();
    for (const auto &dep : raw.dependencies)
    {
        SemVer v;
        std::string err;
        if (!parseSemVer(dep.second.first, v, err))
        {
            errors.push_back(path + ":" + std::to_string(dep.second.second) +
                             ": dependency `" + dep.first + "`: " + err);
            continue;
        }
        if (entries.count(dep.first))
        {
            errors.push_back(path + ":" + std::to_string(dep.second.second) +
                             ": duplicate lock entry `" + dep.first + "`");
            continue;
        }
        entries[dep.first] = {dep.second.first, dep.second.second};
    }
    return errors.size() == before;
}

struct GraphValidator
{
    const ManifestOptions &options;
    std::vector<std::string> &errors;

    // canonical manifest path -> manifest
    std::map<std::string, PackageManifest> loaded;
    // name -> lock requirement (from all reachable manifests)
    std::map<std::string, std::vector<std::pair<std::string, std::string>>> requirements;
    std::vector<std::string> stack;
    std::map<std::string, bool> visiting;
    std::map<std::string, bool> done;

    GraphValidator(const ManifestOptions &options, std::vector<std::string> &errors)
        : options(options), errors(errors) {}

    void visitPackage(const PackageManifest &m)
    {
        stack.push_back(m.name);
        validateCapabilityAgainstOptions(m, options, errors);

        for (const auto &dep : m.dependencies)
        {
            requirements[dep.first].emplace_back(dep.second, m.name);

            std::string depPath;
            if (!findVendoredManifest(m.directory, dep.first, depPath) &&
                !findVendoredManifest(rootDir, dep.first, depPath))
                continue;

            if (visiting[depPath])
            {
                size_t start = 0;
                while (start < stack.size() && stack[start] != dep.first)
                    ++start;
                if (start == stack.size())
                    start = 0;
                std::string cycle;
                for (size_t i = start; i < stack.size(); ++i)
                    cycle += stack[i] + " -> ";
                cycle += dep.first;
                errors.push_back(m.path + ": D++ package dependency cycle detected: " +
                                 cycle);
                continue;
            }
            if (done[depPath])
                continue;

            PackageManifest depManifest;
            std::vector<std::string> depErrors;
            if (!parseManifestFile(depPath, depManifest, depErrors))
            {
                for (auto &e : depErrors)
                    errors.push_back(e);
                continue;
            }
            if (depManifest.name != dep.first)
                errors.push_back(depPath + ": dependency directory `" + dep.first +
                                 "` contains manifest for package `" +
                                 depManifest.name + "`");

            std::vector<ReqPart> req;
            std::string err;
            if (!parseRequirement(dep.second, req, err))
            {
                errors.push_back(m.path + ": dependency `" + dep.first + "`: " + err);
            }
            else
            {
                SemVer depVer;
                std::string verr;
                if (parseSemVer(depManifest.version, depVer, verr) &&
                    !versionSatisfies(depVer, req))
                {
                    errors.push_back(depPath + ": dependency `" + dep.first +
                                     "` version `" + depManifest.version +
                                     "` does not satisfy requirement `" + dep.second + "`");
                }
            }

            for (const auto &cap : depManifest.capabilities)
            {
                if (cap == "no-gc")
                    continue;
                if (!m.hasCapability(cap))
                {
                    if (cap == "needs-usegc" && m.hasNoGC())
                        errors.push_back(m.path + ": package `" + m.name +
                                         "` declares `no-gc` but depends on `" + dep.first +
                                         "` which needs `@usegc`");
                    else
                        errors.push_back(m.path + ": dependency `" + dep.first +
                                         "` declares `" + cap + "`, but package `" +
                                         m.name + "` does not declare it in capabilities");
                }
            }

            visiting[depPath] = true;
            visitPackage(depManifest);
            visiting[depPath] = false;
            done[depPath] = true;
            loaded[depPath] = depManifest;
        }
        stack.pop_back();
    }

    bool collectVendoredLockEntries(std::map<std::string, std::string> &resolved)
    {
        for (const auto &req : requirements)
        {
            bool found = false;
            std::string foundVersion;
            for (const auto &loadedPkg : loaded)
            {
                const auto &m = loadedPkg.second;
                if (m.name != req.first)
                    continue;
                if (found && foundVersion != m.version)
                {
                    errors.push_back("cannot write lockfile: dependency `" +
                                     req.first + "` resolves to multiple vendored versions (`" +
                                     foundVersion + "` and `" + m.version + "`)");
                    break;
                }
                found = true;
                foundVersion = m.version;
            }
            if (!found)
            {
                errors.push_back("cannot write lockfile: dependency `" + req.first +
                                 "` is not vendored under vendor/<name>/dpp.toml or "
                                 "deps/<name>/dpp.toml");
                continue;
            }
            resolved[req.first] = foundVersion;
        }
        return errors.empty();
    }

    std::string lockfileWritePath(const std::string &explicitLock) const
    {
        std::string lockPath = explicitLock;
        if (lockPath.empty())
        {
            lockPath = rootDir;
            if (!lockPath.empty() && lockPath.back() != '/')
                lockPath += '/';
            lockPath += "dpp.lock";
        }
        return lockPath;
    }

    static std::string formatLockfile(const std::map<std::string, std::string> &resolved)
    {
        std::ostringstream out;
        out << "[resolved]\n";
        for (const auto &entry : resolved)
            out << entry.first << " = \"" << entry.second << "\"\n";
        return out.str();
    }

    bool writeGeneratedLockfile(const std::string &explicitLock)
    {
        std::map<std::string, std::string> resolved;
        if (!collectVendoredLockEntries(resolved))
            return false;

        const std::string lockPath = lockfileWritePath(explicitLock);
        const std::string contents = formatLockfile(resolved);

        std::ofstream out(lockPath, std::ios::binary | std::ios::trunc);
        if (!out)
        {
            errors.push_back("cannot write lockfile `" + lockPath + "`");
            return false;
        }
        out << contents;
        out.flush();
        if (!out)
        {
            errors.push_back("cannot write lockfile `" + lockPath + "`");
            return false;
        }
        return true;
    }

    bool validateLockfile(const std::string &explicitLock)
    {
        std::string lockPath = explicitLock;
        if (lockPath.empty())
        {
            std::string candidate = loaded.empty() ? std::string() : "";
            // Auto-detect sibling dpp.lock of the root manifest.
            lockPath = rootDir;
            if (!lockPath.empty() && lockPath.back() != '/')
                lockPath += '/';
            lockPath += "dpp.lock";
            if (!llvm::sys::fs::exists(lockPath))
                return true;
        }
        else if (!llvm::sys::fs::exists(lockPath))
        {
            errors.push_back("lockfile `" + lockPath + "` does not exist");
            return false;
        }

        std::map<std::string, LockEntry> entries;
        if (!parseLockfileImpl(lockPath, entries, errors))
            return false;

        for (const auto &entry : entries)
        {
            auto reqIt = requirements.find(entry.first);
            if (reqIt == requirements.end())
            {
                errors.push_back(lockPath + ":" +
                                 std::to_string(entry.second.line) +
                                 ": lockfile contains unknown dependency `" +
                                 entry.first + "`");
                continue;
            }
            SemVer lockedVer;
            std::string verr;
            if (!parseSemVer(entry.second.version, lockedVer, verr))
                continue;
            for (const auto &reqItem : reqIt->second)
            {
                std::vector<ReqPart> req;
                std::string err;
                if (parseRequirement(reqItem.first, req, err) &&
                    !versionSatisfies(lockedVer, req))
                {
                    errors.push_back(lockPath + ":" +
                                     std::to_string(entry.second.line) +
                                     ": locked version `" + entry.second.version +
                                     "` of `" + entry.first +
                                     "` does not satisfy requirement `" +
                                     reqItem.first + "`");
                }
            }
        }

        for (const auto &req : requirements)
        {
            if (!entries.count(req.first))
            {
                errors.push_back(lockPath + ": missing dependency `" + req.first + "`");
                continue;
            }
            // If the dependency is vendored, lock must pin the vendored version.
            for (const auto &loadedPkg : loaded)
            {
                const auto &m = loadedPkg.second;
                if (m.name == req.first &&
                    entries[req.first].version != m.version)
                {
                    errors.push_back(lockPath + ": entry for `" + req.first +
                                     "` pins `" + entries[req.first].version +
                                     "`, but vendored manifest has version `" +
                                     m.version + "`");
                }
            }
        }
        return errors.empty();
    }

    std::string rootDir;
};

} // namespace

bool PackageManifest::hasCapability(const std::string &capability) const
{
    return std::find(capabilities.begin(), capabilities.end(), capability) !=
           capabilities.end();
}

bool parseManifestFile(const std::string &path,
                       PackageManifest &out,
                       std::vector<std::string> &errors)
{
    RawManifest raw;
    std::set<std::string> sections = {"", "package", "dependencies"};
    size_t before = errors.size();
    if (!parseMiniToml(path, sections, false, raw, errors))
        return false;
    if (!validateParsedManifest(path, raw, out, errors))
        return false;
    return errors.size() == before;
}

bool parseLockfile(const std::string &path,
                   std::vector<std::pair<std::string, std::string>> &resolved,
                   std::vector<std::string> &errors)
{
    std::map<std::string, LockEntry> entries;
    if (!parseLockfileImpl(path, entries, errors))
        return false;
    resolved.clear();
    for (const auto &entry : entries)
        resolved.emplace_back(entry.first, entry.second.version);
    return true;
}

bool loadAndValidatePackage(const std::string &manifestPath,
                            const ManifestOptions &options,
                            PackageManifest &root,
                            std::vector<std::string> &errors)
{
    size_t before = errors.size();
    if (!parseManifestFile(manifestPath, root, errors))
        return false;

    GraphValidator validator(options, errors);
    validator.rootDir = root.directory;
    validator.visiting[manifestPath] = true;
    validator.visitPackage(root);
    validator.visiting[manifestPath] = false;
    validator.done[manifestPath] = true;
    validator.loaded[manifestPath] = root;
    if (options.writeLockfile)
    {
        if (errors.size() == before &&
            validator.writeGeneratedLockfile(options.lockfilePath) &&
            errors.size() == before)
            validator.validateLockfile(options.lockfilePath);
    }
    else
        validator.validateLockfile(options.lockfilePath);

    return errors.size() == before;
}

} // namespace dpp
