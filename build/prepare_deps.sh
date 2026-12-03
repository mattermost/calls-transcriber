#!/bin/bash
set -ex

OPUS_VERSION=$1
OPUS_SHA=$2
WHISPER_VERSION=$3
WHISPER_SHA=$4
MODELS=$5
ONNX_VERSION=$6
TARGET_ARCH=$7
AZURE_SDK_VERSION=$8
AZURE_SDK_SHA=$9
IS_BUILD=${10}
ONNX_ARCH=x64
# Microsoft.ML.OnnxRuntime NuGet package; contains both linux-x64 and linux-arm64.
ONNX_SHA=e1fdeb5359407c948569905b4eb76af50b8bdb38b2bd3f2ad6516fe4a7186d6a
CMAKE_VERSION="4.0.3"
CMAKE_ARCH=x86_64
CMAKE_SHA=585ae9e013107bc8e7c7c9ce872cbdcbdff569e675b07ef57aacfb88c886faac
CMAKE_ARGS=""
if [ "$TARGET_ARCH" == "arm64" ]; then
	ONNX_ARCH=arm64
	CMAKE_ARCH=aarch64
	CMAKE_SHA=391da1544ef50ac31300841caaf11db4de3976cdc4468643272e44b3f4644713

	echo "Adding CMAKE_ARGS on detected arm64 host";
	CMAKE_ARGS="-DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a"
else
	# Build for a fixed baseline rather than the build host's CPU
	# (-march=native), otherwise the image can crash with SIGILL on CPUs that
	# lack extensions the build host had (e.g. AVX-512).
	# Keep in sync with checkCPUFeatures in cmd/transcriber/cpucheck_amd64.go.
	echo "Adding CMAKE_ARGS for x86_64 baseline (AVX2, FMA, F16C; no BMI2/AVX-512)";
	CMAKE_ARGS="-DGGML_NATIVE=OFF -DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_BMI2=OFF -DGGML_AVX512=OFF"
fi


CMAKE_BASE="cmake-$CMAKE_VERSION-linux-$CMAKE_ARCH"
CMAKE_PATH="/tmp/$CMAKE_BASE/bin"

cd /tmp && \
wget "https://github.com/Kitware/CMake/releases/download/v$CMAKE_VERSION/$CMAKE_BASE.tar.gz" && \
echo "$CMAKE_SHA $CMAKE_BASE.tar.gz" | sha256sum --check && \
tar xf "$CMAKE_BASE.tar.gz" && \
wget https://downloads.xiph.org/releases/opus/opus-${OPUS_VERSION}.tar.gz && \
echo "${OPUS_SHA} opus-${OPUS_VERSION}.tar.gz" | sha256sum --check && \
tar xf opus-${OPUS_VERSION}.tar.gz && \
cd opus-${OPUS_VERSION} && \
./configure && \
make -j4 && \
cd /tmp && \
wget https://github.com/ggerganov/whisper.cpp/archive/refs/tags/v${WHISPER_VERSION}.tar.gz && \
echo "${WHISPER_SHA} v${WHISPER_VERSION}.tar.gz" | sha256sum --check && \
tar xf v${WHISPER_VERSION}.tar.gz && \
cd whisper.cpp-${WHISPER_VERSION} && \
for model in ${MODELS}; do ./models/download-ggml-model.sh "${model}"; done && \
PATH="$PATH:$CMAKE_PATH" cmake -B build ${CMAKE_ARGS} && \
PATH="$PATH:$CMAKE_PATH" cmake --build build -j --config Release && \
cd /tmp && \
wget -O onnxruntime-${ONNX_VERSION}.nupkg https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/${ONNX_VERSION}/microsoft.ml.onnxruntime.${ONNX_VERSION}.nupkg && \
echo "${ONNX_SHA} onnxruntime-${ONNX_VERSION}.nupkg" | sha256sum --check && \
mkdir onnxruntime-nupkg && \
(cd onnxruntime-nupkg && "$CMAKE_PATH/cmake" -E tar xf ../onnxruntime-${ONNX_VERSION}.nupkg) && \
mkdir -p onnxruntime-linux-${ONNX_VERSION}/lib && \
mv onnxruntime-nupkg/build/native/include onnxruntime-linux-${ONNX_VERSION}/include && \
mv onnxruntime-nupkg/runtimes/linux-${ONNX_ARCH}/native/libonnxruntime.so onnxruntime-linux-${ONNX_VERSION}/lib/libonnxruntime.so.${ONNX_VERSION} && \
ln -s libonnxruntime.so.${ONNX_VERSION} onnxruntime-linux-${ONNX_VERSION}/lib/libonnxruntime.so && \
rm -rf onnxruntime-nupkg && \
wget https://csspeechstorage.blob.core.windows.net/drop/${AZURE_SDK_VERSION}/SpeechSDK-Linux-${AZURE_SDK_VERSION}.tar.gz && \
echo "${AZURE_SDK_SHA} SpeechSDK-Linux-${AZURE_SDK_VERSION}.tar.gz" | sha256sum --check && \
tar xf SpeechSDK-Linux-${AZURE_SDK_VERSION}.tar.gz && \
mv /tmp/SpeechSDK-Linux-${AZURE_SDK_VERSION}/lib/x64 /tmp/SpeechSDK-Linux-${AZURE_SDK_VERSION}/lib/amd64
