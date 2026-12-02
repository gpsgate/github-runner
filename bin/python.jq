# Print "<version> <url>" of the newest stable build matching $version.
# $version matches a Python version exactly or as a prefix, e.g. 3.12 matches 3.12.16.
# $platform is the Ubuntu version, e.g. 26.04.
# $arch is the target architecture as named in the manifest, e.g. x64 or arm64.
first(
  .[]
  | select(.stable and (.version == $version or (.version | startswith($version + "."))))
  | .version as $found
  | .files[]
  | select(.platform == "linux" and .platform_version == $platform and .arch == $arch)
  | "\($found) \(.download_url)"
) // empty
