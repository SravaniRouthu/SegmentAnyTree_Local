# SegmentAnyTree Universal — Complete First-Run Guide
## Laptop (Windows) and CyVerse — CPU and GPU (if you already have NVIDIA)

**Version:** Universal launcher first. No NVIDIA driver install required — GPU is used only if your machine already has a working NVIDIA setup.

---

# Before you start — the one idea to understand

You **do not** install Python, Ubuntu, or SegmentAnyTree source code on your laptop.

Everything runs inside **Docker images** (pre-built boxes that already contain Linux, Python, SegmentAnyTree, and MinkowskiEngine).

**“Universal”** means one script picks the right image for your machine:

```
run_sat_once.ps1
    │
    ├─ Try GPU image (cu128)  → only if NVIDIA already works
    ├─ Try GPU image (cu124)  → only if NVIDIA already works
    └─ Use CPU image (v16)    → always works (your proven path)
```

You never need to guess which image to use. The script does it.

---

# PART 1 — What to download (only what you need)

## Required for everyone

| What | Why | How to get it |
|------|-----|---------------|
| **Docker Desktop** (laptop only) | Runs SegmentAnyTree on Windows | https://www.docker.com/products/docker-desktop/ |
| **3 Docker images** | The actual SegmentAnyTree app | `docker pull` commands in Part 3 |
| **Your `.laz` files** | Input point clouds | Your own data |
| **SegmentAnyTree-Universal folder** | Universal run script | `C:\Users\rs3234\Downloads\SegmentAnyTree-Universal` |

## Optional — only if you already have NVIDIA

| What | When |
|------|------|
| GPU Docker images (`gpu-cu124`, `gpu-cu128`) | Your laptop or CyVerse VM **already** has NVIDIA GPU + driver working |
| Nothing extra to download | We do **not** ask you to install or update NVIDIA drivers in this guide |

## Do NOT download (not needed)

- Python from python.org
- Ubuntu ISO
- CUDA Toolkit
- SegmentAnyTree GitHub zip
- MinkowskiEngine source code
- NVIDIA driver installer (unless you want GPU later on your own)

## Reference links (read only, not required downloads)

- SegmentAnyTree paper: https://doi.org/10.1016/j.rse.2024.114367
- Official repo: https://github.com/SmartForest-no/SegmentAnyTree
- CyVerse Atmosphere: https://atmo.cyverse.org/
- Docker Desktop: https://www.docker.com/products/docker-desktop/

---

# PART 2 — Laptop setup (Windows) step by step

## Step 2.1 — Install Docker Desktop

Docker Desktop includes **WSL2** (a small Linux layer Windows needs). You do **not** download Ubuntu separately.

### Download and install

1. Open browser → go to **https://www.docker.com/products/docker-desktop/**
2. Click **Download for Windows**
3. Double-click the downloaded `.exe`
4. If Windows asks permission → click **Yes**
5. Leave these **checked** during install:
   - ✅ **Use WSL 2 instead of Hyper-V**
   - ✅ **Add shortcut to desktop**
6. Click **Install** → when done, **restart** your computer

### First open — Docker Desktop settings

1. Open **Docker Desktop** from Start menu (whale icon)
2. Accept terms if asked
3. If it offers to **install / enable WSL 2** → click **Install** and wait
4. Wait until bottom-left says **Engine running** (green)

#### Settings (gear icon, top-right)

**General tab**
- ✅ **Use the WSL 2 based engine** — must be ON

**Resources → WSL Integration**
1. Click **Resources** (left side)
2. Click **WSL Integration**
3. Turn **ON**: **Enable integration with my default WSL distro**
4. If **Ubuntu** appears in the list → turn it **ON**
5. Click **Apply & Restart**

**Why WSL?** Docker on Windows runs Linux containers. WSL2 is the Linux layer. You never need to open Ubuntu yourself for SegmentAnyTree.

### Test Docker

1. Press **Windows key** → type **PowerShell** → open it
2. Run:

```powershell
docker version
```

| What it does | Good result | Bad result |
|--------------|-------------|------------|
| Checks Docker is installed and running | Shows `Client:` and `Server:` versions | “error during connect” → open Docker Desktop, wait for green Engine |

---

## Step 2.2 — Create folders and add your data

1. Open **File Explorer**
2. Go to your user folder (e.g. `C:\Users\rs3234\`)
3. Create:

```
sat_test\
    input\     ← put your .laz files here
    output\    ← results appear here automatically
```

Example: copy `clean_file.laz` into `C:\Users\rs3234\sat_test\input\`

---

## Step 2.3 — Download the Docker images

Open **PowerShell**. Run each line **one at a time**. Downloads are large (many GB) — wait for each to finish.

### Image 1 — CPU (required)

```powershell
docker pull rs3234/segmentanytree-patched:v16
```

| Part | Meaning |
|------|---------|
| `docker` | Docker program |
| `pull` | Download image from internet |
| `rs3234/segmentanytree-patched:v16` | CPU image — always works |

### Image 2 — GPU older NVIDIA (optional — pull if you might have NVIDIA)

```powershell
docker pull rs3234/segmentanytree:gpu-cu124
```

For: RTX 20xx/30xx/40xx, T4, A100, etc. **Only used if universal script detects working GPU.**

### Image 3 — GPU newest NVIDIA (optional — pull if you might have NVIDIA)

```powershell
docker pull rs3234/segmentanytree:gpu-cu128
```

For: Blackwell, RTX 50xx, sm_12.x cards. **Only used if universal script detects working GPU.**

### Confirm downloads

```powershell
docker images
```

You should see `segmentanytree` listed. CPU image `v16` is the minimum required.

---

# PART 3 — How to run (USE UNIVERSAL — main method)

## Laptop — one command (recommended)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\rs3234\Downloads\SegmentAnyTree-Universal\run_sat_once.ps1"
```

### What every part means

| Part | Why |
|------|-----|
| `powershell` | Runs a script on Windows |
| `-NoProfile` | Starts clean — fewer hidden settings |
| `-ExecutionPolicy Bypass` | Lets Windows run the script (security setting) |
| `-File "...\run_sat_once.ps1"` | Path to the universal runner |

### What the script does automatically

1. Checks Docker is running
2. Checks if `gpu-cu128` image exists → runs GPU probe inside container
3. If probe passes → uses **GPU cu128**
4. Else tries `gpu-cu124` probe
5. If that passes → uses **GPU cu124**
6. If no GPU or probe fails → uses **CPU v16** (safe fallback)
7. Reads `.laz` from `C:\Users\rs3234\sat_test\input`
8. Writes results to `C:\Users\rs3234\sat_test\output`

**You do not pick CPU vs GPU.** The script does.

### Success looks like

- Console shows `SUCCESS: Outputs created for ...`
- File in output folder, e.g. `clean_file_out.laz`
- Exit code `0`

### If you have no NVIDIA GPU

The script quietly uses CPU. No error. No extra steps.

### If you have NVIDIA but driver is old or broken

The GPU probe fails → script falls back to CPU automatically. Still works, slower.

---

# PART 4 — CyVerse setup and universal run

CyVerse gives you a **remote Linux computer**. Same Docker images, same logic.

## Step 4.1 — Launch instance

1. Go to **https://atmo.cyverse.org/**
2. **Launch New Instance**
3. Choose **Ubuntu 22.04**
4. **CPU only:** any medium instance
5. **GPU (if your instance already has NVIDIA):** pick a GPU instance type
6. Wait until **Active**, note the **IP address**

## Step 4.2 — Connect by SSH

```bash
ssh -i /path/to/your_key.pem ubuntu@YOUR_CYVERSE_IP
```

| Part | Meaning |
|------|---------|
| `ssh` | Remote terminal connection |
| `-i ...key.pem` | Your private key file |
| `ubuntu@IP` | User and address of cloud machine |

## Step 4.3 — Install Docker (one-time on CyVerse)

```bash
sudo apt-get update
sudo apt-get install -y docker.io
sudo usermod -aG docker $USER
newgrp docker
docker version
```

| Command | Why |
|---------|-----|
| `apt-get update` | Refresh software list |
| `install docker.io` | Install Docker |
| `usermod -aG docker` | Let you run Docker without sudo |
| `docker version` | Confirm it works |

**GPU on CyVerse:** If your instance already has NVIDIA (check with `nvidia-smi`), you may also need NVIDIA Container Toolkit — only if `docker run --gpus all` fails. We do not cover driver install here; CyVerse GPU images usually ship with drivers.

## Step 4.4 — Folders and images on CyVerse

```bash
mkdir -p ~/sat_test/input ~/sat_test/output
```

Upload `.laz` files to `~/sat_test/input/` (scp, Data Store, or web upload).

Pull images:

```bash
docker pull rs3234/segmentanytree-patched:v16
docker pull rs3234/segmentanytree:gpu-cu124
docker pull rs3234/segmentanytree:gpu-cu128
```

## Step 4.5 — CyVerse universal run (manual version of the same logic)

CyVerse has no PowerShell script. Use this decision order (same as universal):

### Step A — Check if GPU exists (optional)

```bash
nvidia-smi
```

| Result | Meaning |
|--------|---------|
| Shows GPU name and table | NVIDIA already works → try GPU image below |
| “command not found” or error | No GPU → use CPU command |

### Step B — CPU run (always works)

```bash
docker run --rm \
  -e WANDB_MODE=disabled \
  -e CUDA_VISIBLE_DEVICES= \
  -v "$HOME/sat_test/input:/input" \
  -v "$HOME/sat_test/output:/output" \
  rs3234/segmentanytree-patched:v16 \
  /input /output /tmp/sat_temp
```

| Flag | Why |
|------|-----|
| `docker run` | Start container |
| `--rm` | Delete container when done |
| `-e WANDB_MODE=disabled` | Turn off logging service (not needed) |
| `-e CUDA_VISIBLE_DEVICES=` | Hide GPU → force CPU |
| `-v "$HOME/.../input:/input"` | Share your input folder with container |
| `-v "$HOME/.../output:/output"` | Results saved to your CyVerse disk |
| `v16` | CPU image |
| `/input /output /tmp/sat_temp` | Where to read/write inside container |

### Step C — GPU run (only if `nvidia-smi` worked)

Try newest first (Blackwell / sm_12.x):

```bash
docker run --rm --gpus all \
  -e CUDA_VISIBLE_DEVICES=0 \
  -e WANDB_MODE=disabled \
  -v "$HOME/sat_test/input:/input" \
  -v "$HOME/sat_test/output:/output" \
  rs3234/segmentanytree:gpu-cu128 \
  /input /output /tmp/sat_temp
```

If that errors with CUDA / MinkowskiEngine kernel message, try older GPU image:

```bash
docker run --rm --gpus all \
  -e CUDA_VISIBLE_DEVICES=0 \
  -e WANDB_MODE=disabled \
  -v "$HOME/sat_test/input:/input" \
  -v "$HOME/sat_test/output:/output" \
  rs3234/segmentanytree:gpu-cu124 \
  /input /output /tmp/sat_temp
```

If both GPU commands fail → use **Step B CPU command**. That is the universal fallback.

| Extra GPU flag | Why |
|----------------|-----|
| `--gpus all` | Give container access to GPU (only if NVIDIA already set up) |
| `CUDA_VISIBLE_DEVICES=0` | Use first GPU only |

---

# PART 5 — Why universal instead of one image?

| Question | Answer |
|----------|--------|
| Why not one “universal” Docker image? | MinkowskiEngine is **compiled** for specific GPU chip types. One image cannot cover every NVIDIA generation forever. |
| What does “universal” mean here? | **Smart launcher** picks cpu / cu124 / cu128 automatically. |
| Why 3 images? | CPU always works. cu124 = older NVIDIA. cu128 = newest NVIDIA. |
| Do I need all 3? | **CPU image required.** GPU images optional but recommended so universal can use GPU when available. |

---

# PART 6 — When something goes wrong

| Problem | What it means | Fix |
|---------|---------------|-----|
| `Docker is not running` | Docker Desktop not started | Open Docker Desktop → wait for **Engine running** |
| `error during connect` | Same as above | Restart Docker Desktop; or `wsl --shutdown` then reopen Docker |
| `Input folder not found` | No input path | Create `sat_test\input` and add `.laz` files |
| `image not found` | Image not pulled | Run `docker pull rs3234/segmentanytree-patched:v16` |
| GPU probe fails, uses CPU | Normal if no NVIDIA or driver issue | **Not a failure** — CPU still produces output |
| `could not select device driver` with `--gpus` | Docker cannot use GPU | Skip GPU — universal already falls back to CPU. On CyVerse, use CPU command. |
| `no kernel image for execution on device` | Wrong GPU image for your chip | Try other GPU image, then CPU |
| dask `FutureWarning` / `null byte` warning | Harmless library noise | Ignore if `.laz` output exists |
| `No instances detected` | No trees in that file | Normal for some tiles — not always an error |
| Segfault but output file exists | Known quirk | If `*_out.laz` is in output → success |

**Golden rule:** If anything GPU-related fails, CPU image `v16` always works. Universal does this for you on the laptop.

---

# PART 7 — Quick reference card

## Laptop — universal (use this every time)

```powershell
docker pull rs3234/segmentanytree-patched:v16
docker pull rs3234/segmentanytree:gpu-cu124
docker pull rs3234/segmentanytree:gpu-cu128

powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\rs3234\Downloads\SegmentAnyTree-Universal\run_sat_once.ps1"
```

**Input:** `C:\Users\rs3234\sat_test\input`  
**Output:** `C:\Users\rs3234\sat_test\output`

## CyVerse — CPU (always works)

```bash
docker pull rs3234/segmentanytree-patched:v16
docker run --rm -e WANDB_MODE=disabled -e CUDA_VISIBLE_DEVICES= -v "$HOME/sat_test/input:/input" -v "$HOME/sat_test/output:/output" rs3234/segmentanytree-patched:v16 /input /output /tmp/sat_temp
```

## CyVerse — GPU (only if `nvidia-smi` already works)

```bash
docker run --rm --gpus all -e CUDA_VISIBLE_DEVICES=0 -e WANDB_MODE=disabled -v "$HOME/sat_test/input:/input" -v "$HOME/sat_test/output:/output" rs3234/segmentanytree:gpu-cu128 /input /output /tmp/sat_temp
```

If fails → try `gpu-cu124` → if still fails → use CPU command above.

---

# PART 8 — Summary

| Platform | What to install | How to run |
|----------|-----------------|------------|
| **Laptop** | Docker Desktop only | `run_sat_once.ps1` (universal) |
| **Laptop GPU** | Nothing extra — use GPU if you already have NVIDIA | Universal script detects automatically |
| **CyVerse CPU** | Docker on VM | CPU `docker run` command |
| **CyVerse GPU** | Nothing extra — use GPU if instance has NVIDIA | `nvidia-smi` first, then GPU `docker run`, else CPU |

**No NVIDIA driver install in this guide.** GPU is a bonus if your machine already has it. CPU always works.

---

*Open in Microsoft Word: File → Open → select this file (`FIRST_RUN_GUIDE.md`). Save As → `.docx` if needed.*
