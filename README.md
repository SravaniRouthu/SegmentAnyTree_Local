# Segment Any Tree — read this first

Segment Any Tree (SAT) takes a LiDAR file (`.laz` or `.las` renamed/converted to `.laz`) and tries to **draw a separate ID on every tree**.

You do **not** install Python, CUDA, or SAT yourself.  
A **Docker image** already has Linux + Python + SAT + the trained model. Docker is a box. Your tiles go in; labeled trees come out.

This folder is two things:

1. A **copy of the SAT code** that lives inside that box (so you can read it).
2. A **button to run** the box on this laptop.

---

# 1. What you need on this laptop

| Need | Status on this PC |
|------|-------------------|
| Docker Desktop (WSL2) | Must be running (whale icon; `docker version` works in PowerShell) |
| Image `rs3234/segmentanytree:universal` | Already downloaded (~46 GB) |
| Your `.laz` tiles | You copy them into `input\` |

If Docker is not running: open **Docker Desktop**, wait until it says **Engine running**, then continue.

You do **not** need to `docker pull` again unless the image was deleted.

---

# 2. What is in this folder

```
C:\Users\rs3234\Downloads\SegmentAnyTree_Docker\

  README.md                 ← this file

  input\                    ← YOU put TILE_*.laz here
  output\                   ← SAT writes results here (*_out.laz)

  run\
    run_sat_once.ps1        ← the command you run
    runtime_overlays\       ← small patches applied when Docker starts
    DOCKER_QUICKSTART.md
    FIRST_RUN_GUIDE.md

  image_source\             ← code copied OUT of the Docker image (for reading)
    entrypoint_universal.sh
    opt_sat_scripts\
    mutable-outside-world\  ← the SAT program + trained weights
```

**Important:** editing files under `image_source\` does **not** change the running Docker image. The live program is still inside `rs3234/segmentanytree:universal`. `image_source` is a snapshot so you can see the code.

The huge Python environments (`/opt/sat/venvs`) were **not** copied. They stay inside Docker.

---

# 3. How to run on the laptop (main method)

### Step A — Put data in

1. Open `C:\Users\rs3234\Downloads\SegmentAnyTree_Docker\input`
2. Copy your **`.laz`** files there (grid tiles, e.g. `TILE_0001.laz`).
3. Files must be **`.laz`**. SAT’s loop looks for `*.laz`, not `.las`.
4. Do **not** put empty ground-only clouds. SAT needs 3D trees (canopy height). If the cloud is flat ground, you get no tree IDs.

### Step B — Open PowerShell

```powershell
cd C:\Users\rs3234\Downloads\SegmentAnyTree_Docker\run
```

### Step C — Run (GPU if Docker can see NVIDIA, otherwise it still starts)

```powershell
.\run_sat_once.ps1
```

Use the CPU path if you have no GPU, or GPU fails:

```powershell
.\run_sat_once.ps1 -ForceCpu
```

Re-run tiles that already finished (wipe skip markers):

```powershell
.\run_sat_once.ps1 -ForceRerun
```

Different folders:

```powershell
.\run_sat_once.ps1 -InputDir "C:/path/to/laz" -OutputDir "C:/path/to/out"
```

### Step D — Wait and look at output

When it finishes, open:

`C:\Users\rs3234\Downloads\SegmentAnyTree_Docker\output`

You want files named like **`TILE_0001_out.laz`**.

In CloudCompare, color by **`PredInstance`** (tree ID). Many colors = many trees. One color / almost no points = SAT found no trees (usually the input had no canopy).

---

# 4. Same thing with a plain Docker command

This is what `SegmentAnyTree Universal.docx` shows. Paths must use **forward slashes**.

**GPU:**

```powershell
docker run --rm --gpus all --shm-size=8g -e OMP_NUM_THREADS=1 -v "C:/Users/rs3234/Downloads/SegmentAnyTree_Docker/input:/input" -v "C:/Users/rs3234/Downloads/SegmentAnyTree_Docker/output:/output" rs3234/segmentanytree:universal
```

**CPU:**

```powershell
docker run --rm --shm-size=8g -v "C:/Users/rs3234/Downloads/SegmentAnyTree_Docker/input:/input" -v "C:/Users/rs3234/Downloads/SegmentAnyTree_Docker/output:/output" rs3234/segmentanytree:universal
```

Meaning of the pieces:

- `--rm` — delete the temporary container when done  
- `-v "host:/input"` — your Windows `input` folder is `/input` **inside** Linux  
- `-v "host:/output"` — results appear back on Windows  
- `rs3234/segmentanytree:universal` — the SAT box (CPU + GPU stacks inside; it picks one)

`run_sat_once.ps1` does this **plus** mounts `runtime_overlays` (fixes that help tree IDs write correctly). Prefer the `.ps1` on this laptop.

---

# 5. What happens inside (one tile)

For each `something.laz` in `/input`:

1. Skip if a checkpoint file already says it is done (`something.laz.done`).
2. Copy that one file into a temp folder.
3. Run `run_inference.sh` in `/home/nibio/mutable-outside-world`.
4. The neural net (`PointGroup-PAPER.pt`) labels points as trees vs not, and gives each tree an ID.
5. Merge writes **`something_out.laz`** into `/output`.
6. Mark `something.laz.done` so a crash/restart does not redo successful tiles.

That is why you can stop and start again: finished tiles are skipped.

---

# 6. GPU vs CPU vs CyVerse

| Where | Command |
|-------|---------|
| This laptop, auto | `.\run_sat_once.ps1` |
| This laptop, CPU only | `.\run_sat_once.ps1 -ForceCpu` |
| CyVerse terminal | `sat-run ~/data-store/home/rs3234/SegmentAnyTree/bucket_in_folder/ALS ~/data-store/home/rs3234/SegmentAnyTree/bucket_out_folder/ALS` |

The **universal** image contains three stacks. At start it probes the machine:

- New NVIDIA (Blackwell) → CUDA 12.8 GPU path  
- Older NVIDIA (3090 / 4090 / A100 class) → CUDA 12.4 GPU path  
- No usable GPU → CPU path (slower, still works)

You do not choose the tag yourself when using `universal`.

---

# 7. The code snapshot (`image_source`) — what the files are

All of this is a copy of files that live at **`/home/nibio/mutable-outside-world`** inside Docker.

| File / folder | Role |
|---------------|------|
| `run_checkpointed.sh` | Loop over every `.laz` in the input folder |
| `process_single_file.sh` | One file: copy → inference → copy result out |
| `run_inference.sh` | Starts the SAT inference pipeline |
| `eval.py` | Loads the model and runs PointGroup |
| `torch_points3d\` | Neural-net library (PointGroup, datasets, metrics) |
| `nibio_inference\` | Convert points, write LAS/LAZ (`pandas_to_las.py`) |
| `conf\` | YAML settings (`eval.yaml`, treeins, etc.) |
| `model_file\PointGroup-PAPER.pt` | Trained weights (~635 MB) |
| `entrypoint_universal.sh` | First script Docker runs: pick GPU/CPU, then start the loop |
| `opt_sat_scripts\` | Extra scripts baked into `/opt/sat/scripts` (stack select, patches) |

Weights path in the container: `/home/nibio/mutable-outside-world/model_file/PointGroup-PAPER.pt`

---

# 8. If something goes wrong

**`docker version` fails**  
Docker Desktop is not running. Start it and wait for Engine running.

**No `.laz` / “No .laz files”**  
Put files in `SegmentAnyTree_Docker\input`, names ending in `.laz`.

**Job finishes but no `*_out.laz`**  
Often the input has **no trees** (ground-only / post-harvest / wrong LAS product). SAT cannot invent canopy. Check the input in CloudCompare first (should look 3D, not a flat sheet).

**“No instances” / skip / IndexError**  
Same issue: too few off-ground points for the clustering step.

**GPU error, then nothing**  
Run `.\run_sat_once.ps1 -ForceCpu`.

**Want to redo a tile**  
Delete that tile’s `.done` file under `input\checkpoints`, or use `-ForceRerun`.

---

# 9. Camp Navajo reminder (your recent data)

Use tiles that still have **height** (2018 `Full_Point_Cloud`, or 2023 **2.1 Classified LAS Tiles**).  
Do **not** feed 2018 `Full_Ground` / old `lazintersectingwithshp` ground files. Those look flat; SAT will not find trees.

Convert `.las` to `.laz` (or rename after converting) before putting files in `input\`.

---

# 10. Image used for this copy

- Name: `rs3234/segmentanytree:universal`
- Copied from this computer’s Docker, not rebuilt
- App root in the container: `/home/nibio/mutable-outside-world`
