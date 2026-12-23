# shellcheck shell=sh
# CUDA toolkit from NVIDIA's repo: put nvcc and friends on PATH.
if [ -d /usr/local/cuda/bin ]; then
  case ":$PATH:" in *:/usr/local/cuda/bin:*) ;; *) PATH="/usr/local/cuda/bin:$PATH" ;; esac
  export PATH CUDA_PATH=/usr/local/cuda
fi
