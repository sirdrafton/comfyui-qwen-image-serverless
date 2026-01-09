#!/bin/bash
set -e
echo "=========================================="
echo "Starting ComfyUI Qwen-Image-2512 Worker"
echo "=========================================="

# Robust download function with retries and fallbacks
download_hf_file() {
    local repo=$1
    local filename=$2
    local dest=$3
    local max_retries=3
    local retry=0
    
    if [ -f "$dest" ]; then
        echo "✓ Already exists: $dest"
        return 0
    fi
    
    echo "Downloading: $filename"
    echo "  From: $repo"
    echo "  To: $dest"
    
    # Create destination directory if needed
    mkdir -p "$(dirname "$dest")"
    
    while [ $retry -lt $max_retries ]; do
        # Method 1: Direct resolve/main URL (works for most HF files)
        if wget -q --show-progress --timeout=60 -O "$dest" \
            "https://huggingface.co/${repo}/resolve/main/${filename}" 2>/dev/null; then
            echo "✓ Downloaded: $filename"
            return 0
        fi
        
        # Method 2: Try with curl and follow redirects
        if curl -L --fail --progress-bar --max-time 600 -o "$dest" \
            "https://huggingface.co/${repo}/resolve/main/${filename}" 2>/dev/null; then
            echo "✓ Downloaded: $filename"
            return 0
        fi
        
        # Method 3: Use huggingface-cli if available
        if command -v huggingface-cli &> /dev/null; then
            if huggingface-cli download "$repo" "$filename" --local-dir "$(dirname "$dest")" 2>/dev/null; then
                # Move file to correct location if needed
                if [ -f "$(dirname "$dest")/$filename" ] && [ "$(dirname "$dest")/$filename" != "$dest" ]; then
                    mv "$(dirname "$dest")/$filename" "$dest"
                fi
                echo "✓ Downloaded via huggingface-cli: $filename"
                return 0
            fi
        fi
        
        retry=$((retry + 1))
        echo "  Retry $retry/$max_retries..."
        sleep 5
    done
    
    echo "✗ FAILED to download: $filename"
    return 1
}

echo ""
echo "=========================================="
echo "Downloading Models..."
echo "=========================================="

# ============================================
# 1. Qwen-Image-2512 GGUF Model (UNET)
# Source: unsloth/Qwen-Image-2512-GGUF
# Size: ~13.1 GB for Q4_K_M
# ============================================
download_hf_file \
    "unsloth/Qwen-Image-2512-GGUF" \
    "qwen-image-2512-Q4_K_M.gguf" \
    "/comfyui/models/unet/qwen-image-2512-Q4_K_M.gguf"

# ============================================
# 2. Qwen2.5-VL-7B CLIP/Text Encoder (GGUF)
# Source: unsloth/Qwen2.5-VL-7B-Instruct-GGUF
# Size: ~4.68 GB for Q4_K_M
# ============================================
download_hf_file \
    "unsloth/Qwen2.5-VL-7B-Instruct-GGUF" \
    "Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf" \
    "/comfyui/models/text_encoders/Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf"

# ============================================
# 3. Qwen Image VAE
# Source: Comfy-Org/Qwen-Image_ComfyUI
# Size: ~254 MB
# ============================================
download_hf_file \
    "Comfy-Org/Qwen-Image_ComfyUI" \
    "split_files/vae/qwen_image_vae.safetensors" \
    "/comfyui/models/vae/qwen_image_vae.safetensors"

# ============================================
# 4. Qwen-Image-2512 Lightning LoRA (4-step)
# Source: lightx2v/Qwen-Image-2512-Lightning
# Size: ~1.7 GB for fp32 version
# Note: Use bf16 version (850MB) if fp32 fails
# ============================================
download_hf_file \
    "lightx2v/Qwen-Image-2512-Lightning" \
    "Qwen-Image-2512-Lightning-4steps-V1.0-fp32.safetensors" \
    "/comfyui/models/loras/Qwen-Image-2512-Lightning-4steps-V1.0.safetensors" \
|| download_hf_file \
    "lightx2v/Qwen-Image-2512-Lightning" \
    "Qwen-Image-2512-Lightning-4steps-V1.0-bf16.safetensors" \
    "/comfyui/models/loras/Qwen-Image-2512-Lightning-4steps-V1.0.safetensors"

echo ""
echo "=========================================="
echo "Verifying Models..."
echo "=========================================="

verify_model() {
    local path=$1
    local name=$2
    if [ -f "$path" ]; then
        local size=$(du -h "$path" | cut -f1)
        echo "✓ $name ($size)"
        return 0
    else
        echo "✗ MISSING: $name"
        return 1
    fi
}

MISSING=0
verify_model "/comfyui/models/unet/qwen-image-2512-Q4_K_M.gguf" "Qwen-Image-2512 UNET (GGUF)" || MISSING=1
verify_model "/comfyui/models/text_encoders/Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf" "Qwen2.5-VL-7B CLIP (GGUF)" || MISSING=1
verify_model "/comfyui/models/vae/qwen_image_vae.safetensors" "Qwen Image VAE" || MISSING=1
verify_model "/comfyui/models/loras/Qwen-Image-2512-Lightning-4steps-V1.0.safetensors" "Lightning LoRA" || MISSING=1

if [ $MISSING -eq 1 ]; then
    echo ""
    echo "WARNING: Some models are missing! Generation may fail."
    echo ""
fi

echo ""
echo "=========================================="
echo "Starting ComfyUI server..."
echo "=========================================="

cd /comfyui
python main.py --listen 0.0.0.0 --port 8188 --disable-auto-launch &

echo "Waiting for ComfyUI to initialize..."
sleep 15

# Check if ComfyUI is running
max_retries=30
retry_count=0
while [ $retry_count -lt $max_retries ]; do
    if curl -s http://127.0.0.1:8188/system_stats > /dev/null 2>&1; then
        echo "✓ ComfyUI is running!"
        break
    fi
    echo "Waiting for ComfyUI... (attempt $((retry_count+1))/$max_retries)"
    sleep 2
    retry_count=$((retry_count+1))
done

if [ $retry_count -eq $max_retries ]; then
    echo "WARNING: ComfyUI may not have started properly"
fi

echo ""
echo "=========================================="
echo "Starting RunPod handler..."
echo "=========================================="
cd /
python -u /handler.py
