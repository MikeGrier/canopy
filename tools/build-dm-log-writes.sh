#!/usr/bin/env bash
# Copyright (c) Michael Grier.
# Build and optionally load the WSL kernel's dm-log-writes module; run as root in the guest.
set -euo pipefail

release=$(uname -r)
case "$release" in
    *-microsoft-standard-WSL2) version=${release%-microsoft-standard-WSL2} ;;
    *) echo "not a Microsoft WSL2 kernel: $release" >&2; exit 2 ;;
esac
tag=linux-msft-wsl-$version
cache=${ACADIA_KERNEL_CACHE:-/var/tmp/acadia-dm-log-writes}/$release
source=$cache/source
module_dir=/lib/modules/$release
url=https://github.com/microsoft/WSL2-Linux-Kernel.git
expected=${ACADIA_KERNEL_COMMIT:-}
if [[ $release == 6.18.64.2-microsoft-standard-WSL2 && -z $expected ]]; then
    expected=3982a2100b5f763d875296f55a21df102a9c7dca
fi
if [[ $(id -u) != 0 ]]; then echo 'run this script as root in WSL (wsl -u root)' >&2; exit 2; fi
for tool in git make gcc gzip modprobe find awk nm install depmod flex bison pahole; do command -v "$tool" >/dev/null || { echo "missing $tool" >&2; exit 2; }; done
if [[ ! -r /proc/config.gz ]]; then echo 'the running WSL kernel does not expose /proc/config.gz' >&2; exit 2; fi
compiler_major=$(gzip -dc /proc/config.gz | sed -n 's/^CONFIG_GCC_VERSION=\([0-9][0-9]\).*/\1/p')
compiler_major=${compiler_major#0}
compiler=${ACADIA_KERNEL_CC:-gcc-$compiler_major}
command -v "$compiler" >/dev/null || { echo "missing $compiler (install gcc-$compiler_major and gcc-$compiler_major-plugin-dev)" >&2; exit 2; }
mkdir -p "$cache"
if [[ ! -d $source/.git ]]; then git init -q "$source"; fi
if ! git -C "$source" remote get-url origin >/dev/null 2>&1; then git -C "$source" remote add origin "$url"; fi
if [[ $(git -C "$source" remote get-url origin) != "$url" ]]; then echo "unexpected kernel source origin: $source" >&2; exit 2; fi
if [[ -z $(git -C "$source" tag --list "$tag") ]]; then git -C "$source" fetch --depth 1 origin "refs/tags/$tag:refs/tags/$tag"; fi
if [[ -n $expected && $(git -C "$source" rev-parse "$tag^{commit}") != "$expected" ]]; then echo "kernel tag $tag did not match $expected" >&2; exit 2; fi
git -C "$source" checkout -q --detach "$tag"
printf 'WSL kernel: %s (%s)\n' "$release" "$(git -C "$source" rev-parse HEAD)"

gzip -dc /proc/config.gz > "$source/.config"
"$source/scripts/config" --file "$source/.config" --module DM_LOG_WRITES
make -s -C "$source" CC="$compiler" LOCALVERSION= olddefconfig
make -s -C "$source" CC="$compiler" LOCALVERSION= -j"${ACADIA_KERNEL_JOBS:-4}" modules_prepare

# WSL ships module objects but not Module.symvers. Reuse their exact exported CRCs; DM is built in.
# The module must not be loaded if a dependency is missing from this map.
find "$module_dir" -type f \( -name '*.ko' -o -name '*.ko.xz' -o -name '*.ko.zst' \) ! -path "$module_dir/extra/dm-log-writes.ko" -print0 | \
    xargs -0 -n1 modprobe --show-modversions | sort -k2,2 -k1,1 -u | \
    awk 'prev == $2 && crc != $1 { print "conflicting CRC: " $2 > "/dev/stderr"; exit 1 } { prev=$2; crc=$1; print $1 "\t" $2 "\tvmlinux\tEXPORT_SYMBOL\t" }' > "$source/Module.symvers"
if [[ ! -s $source/Module.symvers ]]; then echo "no running-kernel symbol versions found in $module_dir" >&2; exit 2; fi
# These GPL exports are built in and not referenced by the stock WSL modules, so their CRCs
# are not in any installed module. Generate them from the exact kernel's DAX object.
if grep -q '^CONFIG_FS_DAX=y' "$source/.config"; then
    rm -f "$source/drivers/dax/super.o"
    make -s -C "$source" CC="$compiler" LOCALVERSION= -j"${ACADIA_KERNEL_JOBS:-4}" drivers/dax/super.o
    awk '/^#SYMVER dax_(direct_access|zero_page_range|recovery_write) / { print $3 "\t" $2 "\tvmlinux\tEXPORT_SYMBOL_GPL\t" }' "$source/drivers/dax/.super.o.cmd" >> "$source/Module.symvers"
fi

mkdir -p "$cache/module"
printf 'obj-m += dm-log-writes.o\n' > "$cache/module/Makefile"
ln -sf "$source/drivers/md/dm-log-writes.c" "$cache/module/dm-log-writes.c"
rm -f "$cache/module/dm-log-writes.o" "$cache/module/dm-log-writes.ko"
make -s -C "$source" CC="$compiler" LOCALVERSION= -j"${ACADIA_KERNEL_JOBS:-4}" M="$cache/module" modules
module=$cache/module/dm-log-writes.ko
if [[ ! -s $module ]]; then echo "kernel did not produce $module" >&2; exit 2; fi
while IFS= read -r symbol; do
    if ! awk -v symbol="$symbol" '$2 == symbol { found=1 } END { exit !found }' "$source/Module.symvers"; then
        echo "running-kernel CRC unavailable for $symbol; refusing an unversioned module" >&2; exit 2
    fi
done < <(nm -u "$module" | awk '{print $NF}' | grep -vE '^(__.*|\.L.*)$' | sort -u)

install -D -m 0644 "$module" "$module_dir/extra/dm-log-writes.ko"
depmod -a "$release"
if [[ ${1:-} == --load && ! -d /sys/module/dm_log_writes ]]; then insmod "$module"; fi
printf 'module: %s\n' "$module_dir/extra/dm-log-writes.ko"
