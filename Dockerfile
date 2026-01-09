FROM nvidia/cuda:12.1.0-runtime-ubuntu22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PYTHONUNBUFFERED=1

# Install system dependencies
RUN apt-get update && apt-get install -y \
    python3.10 \
    python3-pip \
    python3.10-venv \
    git \
    wget \
    curl \
    unzip \
    bc \
    libgl1-mesa-glx \
    libglib2.0-0 \
    libsm6 \
    libxext6 \
    libxrender-dev \
    libgomp1 \
    && rm -rf /var/lib/apt/lists/*

# Set python3.10 as default
RUN update-alternatives --install /usr/bin/python python /usr/bin/python3.10 1
RUN update-alternatives --install /usr/bin/pip pip /usr/bin/pip3 1

# Install PyTorch with CUDA 12.1
RUN pip install --no-cache-dir torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu121

# Clone ComfyUI
RUN git clone https://github.com/comfyanonymous/ComfyUI.git /comfyui

WORKDIR /comfyui
RUN pip install --no-cache-dir -r requirements.txt

# Install RunPod SDK and additional dependencies
RUN pip install --no-cache-dir runpod gguf huggingface_hub

# Create directories for Qwen Image models
RUN mkdir -p models/unet \
    models/diffusion_models \
    models/clip \
    models/text_encoders \
    models/vae \
    models/loras \
    input \
    output \
    workflows

# Install ComfyUI-GGUF custom node (required for GGUF model loading)
WORKDIR /comfyui/custom_nodes
RUN git clone https://github.com/city96/ComfyUI-GGUF.git && \
    cd ComfyUI-GGUF && \
    pip install --no-cache-dir -r requirements.txt

# Copy any additional custom nodes if needed
COPY custom_nodes/ /comfyui/custom_nodes/

# Install custom node requirements
RUN for dir in /comfyui/custom_nodes/*/; do \
    if [ -f "${dir}requirements.txt" ]; then \
        pip install --no-cache-dir -r "${dir}requirements.txt" || true; \
    fi \
done

# Copy workflows
COPY workflows/ /comfyui/workflows/

# Copy handler and start script
COPY handler.py /handler.py
COPY start.sh /start.sh
RUN chmod +x /start.sh

WORKDIR /
EXPOSE 8188
CMD ["/start.sh"]
