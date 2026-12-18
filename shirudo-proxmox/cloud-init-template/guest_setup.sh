#!/usr/bin/env bash
# Run inside the VM after first boot as the test user
# Shirudo Official Guide: https://docs.shirudo.dev/
set -euxo pipefail

export DEBIAN_FRONTEND=noninteractive

sudo apt-get update -y
sudo apt-get dist-upgrade -y

# VM Tooling:
#   qemu-utils: Create/convert the VM disk image
#   libguestfs-tools: Inspect and modify the VM disk image without booting
#   isc-dhcp-client: DHCP client used by the VM scripts
#   swtpm: Software TPM emulator
#   cloud-image-utils: cloud-localds to build the cloud-init seed image
#   tpm2-tools: TPM related
#   swtpm-tools: Initialise the software TPM state
#   libtss2-tcti-swtpm0t64: TPM related
#   dracut-core: Builds the VM's initrd
#   cryptsetup-bin: Build the initrd
sudo apt-get install -y --no-install-recommends \
    qemu-utils \
    libguestfs-tools \
    isc-dhcp-client \
    swtpm \
    cloud-image-utils \
    tpm2-tools \
    swtpm-tools \
    libtss2-tcti-swtpm0t64 \
    dracut-core \
    cryptsetup-bin

# Virtualisation:
#   qemu-system-x86: QEMU emulator/KVM frontend that boots the target VM
#   cpu-checker: Check if KVM works
sudo apt-get install -y \
    qemu-system-x86 \
    cpu-checker

# Build dependencies for Shirudo:
#   openssl, libssl-dev: OpenSSL runtime/CLI and headers required by Shirudo >= 3.5+
#   pkg-config: Locates compiler flags for the libraries below
#   libtss2-dev: tpm2-tss headers for TPM access
#   libelf-dev: ELF/BTF parsing headers
#   zlib1g-dev: zlib headers
#   libcurl4-openssl-dev: libcurl headers for fetching packages from OCI registries
#   libzstd-dev: zstd headers and static archive linked into the target binary
#   build-essential, gcc: C language toolchain
#   ca-certificates: Trusted CA bundle for HTTPS downloads
#   curl
sudo apt-get install -y \
    openssl libssl-dev \
    pkg-config \
    libtss2-dev libelf-dev \
    zlib1g-dev libcurl4-openssl-dev libzstd-dev \
    build-essential gcc \
    ca-certificates curl

sudo add-apt-repository universe -y
sudo apt-get update -y

# libluajit-5.1-dev: LuaJIT headers, used for Shirudo's Lua decoders
sudo apt-get install -y libluajit-5.1-dev

wget -qO /tmp/llvm.sh https://apt.llvm.org/llvm.sh
chmod +x /tmp/llvm.sh
sudo bash /tmp/llvm.sh 23 all

# LLVM 23 Toolchain:
#   clang-23, llvm-23, llvm-23-dev: Compile BPF programs and provide the BPF target
#   lld-23: LLVM linker
#   libclang-23-dev: libclang headers
sudo apt-get install -y \
    clang-23 \
    llvm-23 \
    llvm-23-dev \
    lld-23 \
    libclang-23-dev

sudo update-alternatives --install /usr/bin/clang clang /usr/bin/clang-23 100
sudo update-alternatives --set clang /usr/bin/clang-23

# Docker Installation
sudo apt-get remove -y docker.io docker-compose docker-compose-v2 \
    docker-doc docker-buildx podman-docker containerd runc 2>/dev/null || true

sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo tee /etc/apt/keyrings/docker.asc > /dev/null
sudo chmod a+r /etc/apt/keyrings/docker.asc

. /etc/os-release
sudo tee /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME:-$VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF

sudo apt-get update -y

sudo apt-get install -y \
    docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin

# Include test user to docker and kvm groups
sudo usermod -aG docker test
sudo usermod -aG kvm test

# memlock unlimited is required by Shirudo. If not set, this might cause issues with Shirudo execution
sudo tee -a /etc/security/limits.conf <<'EOF'
* soft memlock unlimited
* hard memlock unlimited
root soft memlock unlimited
root hard memlock unlimited
EOF

sudo apt-get clean

echo "Downloading Shirudo via Git"
mkdir -p ~/git && cd ~/git
git clone https://github.com/shirudo-dev/shirudo
cd shirudo
testing/vm/kernel-artifact.sh fetch

echo "Running make and make shirudo-build"
make
make shirudo-build

echo "Done. Reboot."
