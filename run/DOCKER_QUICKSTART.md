# Docker Quickstart



SegmentAnyTree runs from **one** pre-built Docker image. **Install Docker, pull `universal`, put `.laz` files in an input folder, run.** No tag selection, no build — mount local `cache` and `checkpoints` folders next to your input/output (or use named volumes at `/tmp/sat_temp` and `/opt/sat/checkpoints`).



The universal image contains:



| Runtime path | GPU | Stack inside image |

|--------------|-----|-------------------|

| Blackwell / sm_120+ | cu128 (default Python) | PyTorch 2.11+cu128, ME sm_120 |

| Ampere / Ada sm_80–89 | cu124 (secondary venv) | PyTorch 2.4+cu124, ME sm_80–89 |

| No GPU / unsupported | CPU fallback | cu128 stack, CUDA hidden |



**Four published tags only** — no separate VICE or vice-terminal image.



| Tag | Architecture | Use when | Size |
|-----|--------------|----------|------|
| **`universal`** | All stacks (auto-select) | **Everyone — one pull** (batch + CyVerse interactive) | ~45–55 GB |
| `gpu-cu128` | Blackwell+ (sm_120+, compute 12.0+) | RTX PRO 2000 Blackwell and newer. PyTorch 2.11+cu128, MinkowskiEngine for sm_120. | ~37 GB |
| `gpu-cu124` | Ampere / Ada (sm_80, sm_86, sm_89) | RTX 3090, 4090, A6000, A100, etc. PyTorch 2.4+cu124. | ~27 GB |
| `cpu` | No NVIDIA GPU | Unsupported GPU or CPU-only hosts | ~27 GB |



`universal` includes [ttyd](https://github.com/tsl0922/ttyd) and `/sat_vice_entrypoint.sh` for CyVerse browser terminals. Default entrypoint is `/entrypoint_universal.sh` (batch). For CyVerse, override the Tool entrypoint to `/sat_vice_entrypoint.sh` and port **7681** — see [CYVERSE_VICE.md](CYVERSE_VICE.md).



## 3 steps (new user)



**1. Pull the image** (one command for all GPUs and CPU):



```powershell

docker pull rs3234/segmentanytree:universal

```



**2. Put `.laz` files in an input folder** (e.g. `C:\sat\input`).



**3. Run** — only input and output paths required:



```powershell

.\docker-run.ps1 -InputDir C:\sat\input -OutputDir C:\sat\output

```



Or double-click `run.bat` from a terminal:



```bat

run.bat -InputDir C:\sat\input -OutputDir C:\sat\output

```



The container auto-selects cu128 / cu124 / CPU by your GPU at runtime. Results appear in your output folder.



## Pure `docker run` (no script)



GPU (any NVIDIA — Blackwell, Ampere, Ada). Named volumes handle cache and checkpoints:



**Windows (PowerShell / cmd):**



```powershell

docker pull rs3234/segmentanytree:universal

docker run --rm --gpus all --shm-size=8g -e OMP_NUM_THREADS=1 `

  -v C:/sat/input:/input -v C:/sat/output:/output `

  -v sat_cache:/tmp/sat_temp -v sat_checkpoints:/opt/sat/checkpoints `

  rs3234/segmentanytree:universal

```



**Linux / macOS:**



```bash

docker pull rs3234/segmentanytree:universal

docker run --rm --gpus all --shm-size=8g -e OMP_NUM_THREADS=1 \

  -v /path/to/input:/input -v /path/to/output:/output \

  -v sat_cache:/tmp/sat_temp -v sat_checkpoints:/opt/sat/checkpoints \

  rs3234/segmentanytree:universal

```



**CPU only** (omit `--gpus all`):



```bash

docker pull rs3234/segmentanytree:universal

docker run --rm --shm-size=8g -e OMP_NUM_THREADS=1 -e SAT_FORCE_CPU=1 -e CUDA_VISIBLE_DEVICES= \

  -v /path/to/input:/input -v /path/to/output:/output \

  -v sat_cache:/tmp/sat_temp -v sat_checkpoints:/opt/sat/checkpoints \

  rs3234/segmentanytree:universal

```



## CPU laptop checklist (OOM / `unexpected EOF`)



If the run stops with `error waiting for container: unexpected EOF` or exit code **137**, Docker killed the container for **out of memory** — not a CyVerse `PermissionError`.



1. **Pull latest universal:** `docker pull rs3234/segmentanytree:universal` (or `-ForcePull`)
2. **Docker Desktop RAM:** Settings → Resources → Memory → **16 GB minimum**, **32 GB** for `.laz` files **>500 MB** on CPU
3. **Smoke test first:** copy `clean_file.laz` (~200 KB) into input, then:



```powershell

.\scripts\docker_run_sat.ps1 -ForcePull -ForceCpu -SmallTestFirst -InputDir C:\sat\input -OutputDir C:\sat\output

```



4. **Large tiles** (e.g. Camp Navajo) on a CPU laptop often OOM — use a GPU machine or a smaller/split tile
5. After a failed eval run, clear `input\cache` and `input\checkpoints` before retrying



Hub digest (verify you have the dataroot fix): `docker inspect rs3234/segmentanytree:universal --format "{{index .RepoDigests 0}}"` — should match a recent `universal` push on [Docker Hub](https://hub.docker.com/r/rs3234/segmentanytree/tags).



## Troubleshooting: "pull access denied"



End-user images live at `rs3234/segmentanytree`. The repo must be **public** (`is_private: false`). Anonymous pulls work; you do **not** need `docker login` for end users.



**Verified pull (no login):**



```powershell

docker logout

docker pull rs3234/segmentanytree:universal

```



Quick check without downloading layers: `docker manifest inspect rs3234/segmentanytree:universal`



**If pull still fails after `docker logout`:**



1. Confirm Hub shows the repo: [rs3234/segmentanytree API](https://hub.docker.com/v2/repositories/rs3234/segmentanytree/)

2. On [Docker Hub → segmentanytree → Settings](https://hub.docker.com/r/rs3234/segmentanytree/settings), set **Visibility → Public** (maintainer only).

3. Corporate firewall blocking `registry-1.docker.io` — use offline tar: `.\scripts\export_docker_images.ps1 -Tags universal`

4. **Wrong tag:** use `:universal` (not `:latest`, `:gpu-cu128`, or `:vice`).



## Advanced



```powershell

# Force CPU fallback

.\docker-run.ps1 -InputDir C:\sat\input -OutputDir C:\sat\output -ForceCpu



# Pin a specific tag (per-SM images)

.\scripts\docker_run_sat.ps1 -InputDir C:\sat\input -OutputDir C:\sat\output -Image rs3234/segmentanytree:gpu-cu124



# Re-pull before run

.\docker-run.ps1 -InputDir C:\sat\input -OutputDir C:\sat\output -ForcePull

```



## Maintainer (build + publish)



1. Create a public repo **`segmentanytree`** on [Docker Hub](https://hub.docker.com/) under account `rs3234`.

2. Build base GPU image if missing: `.\build_gpu_cu128.ps1`

3. Build universal image (includes ttyd for CyVerse VICE):



```powershell

.\scripts\build_universal.ps1

```



CyVerse users override Tool entrypoint to `/sat_vice_entrypoint.sh` — see [CYVERSE_VICE.md](CYVERSE_VICE.md).



4. Log in and push all four official tags:



```powershell

docker login

.\scripts\publish_docker_images.ps1

```



Publishes `cpu`, `gpu-cu128`, `gpu-cu124`, and `universal`.



**Offline transfer:** `.\scripts\export_docker_images.ps1 -Tags universal` → `docker load -i segmentanytree-universal.tar`



## Publish status



| Tag | Size | Docker Hub |
|-----|------|------------|
| **`universal`** | ~45–55 GB | **Primary** — `docker pull rs3234/segmentanytree:universal` |
| `gpu-cu128` | ~37 GB | Blackwell+ sm_120+ (CUDA 12.8) |
| `gpu-cu124` | ~27 GB | Ampere/Ada sm_80–sm_89 (CUDA 12.4) |
| `cpu` | ~27 GB | CPU-only fallback |



Verify: `docker manifest inspect rs3234/segmentanytree:universal`



> **Note:** Deprecated tags (`latest`, `gpu1`, `gpu2`, `vice`, etc.) were removed from Hub. Only the four tags above are official.



## Troubleshooting



### `pull access denied for rs3234/segmentanytree`



1. Copy the image name exactly: `rs3234/segmentanytree` (one `e` in `tree`).

2. Use `docker pull rs3234/segmentanytree:universal`.

3. Verify anonymously: `docker manifest inspect rs3234/segmentanytree:universal`

4. If you set `REGISTRY`, unset it: `Remove-Item Env:REGISTRY -ErrorAction SilentlyContinue`



### Pull works but run exits **2** with almost no output



The container entrypoint fails when the input folder has **no `*.laz` files**. Put at least one `.laz` file in `-InputDir` before running.



`docker-run.ps1` checks for `.laz` files first and prints a clear error instead of exit 2.



### Make a private Docker Hub repo public (maintainer)



1. Sign in at [hub.docker.com](https://hub.docker.com/).

2. **Repositories** → open **segmentanytree**.

3. **Settings** → **Visibility** → **Public** → confirm.

