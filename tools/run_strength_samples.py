"""Launch disjoint batches of Godot model probes. No saves or shared resources are modified."""
import argparse
import concurrent.futures
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".godot" / "strength"

def run(group):
    idx, start, length, prefix, godot, detail = group
    modes = ["selective","detail"] if detail else ["fixed,five,selective"]
    tag = f"{prefix}-{idx:02d}"
    print("Starting", tag, start, length, flush=True)
    with (CACHE / (tag + ".out")).open("wb") as out, (CACHE / (tag + ".err")).open("wb") as err:
        result = subprocess.run([godot, "--headless", "--single-threaded-scene", "--log-file",
            str(CACHE / (tag + ".log")), "--path", str(ROOT), "--script", "res://tests/strength_sample.gd",
            "--", str(start), str(length), tag, *modes], cwd=ROOT, stdout=out, stderr=err,
            timeout=max(180, length * 150))
    output = CACHE / (tag + ".jsonl")
    errors = (CACHE / (tag + ".err")).read_text(encoding="utf-8",errors="replace")
    if result.returncode or "ERROR" in errors or not output.exists() or len(output.read_text(encoding="utf-8").splitlines()) != 1 + length * (1 if detail else 3):
        raise RuntimeError(f"Invalid sample {tag}, inspect its log. {errors[:500]}")
    print("Finished",tag,flush=True)

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--godot",default="godot")
    p.add_argument("--start",type=int,default=1200)
    p.add_argument("--count",type=int,default=80)
    p.add_argument("--workers",type=int,default=4)
    p.add_argument("--prefix",default="hearts3")
    p.add_argument("--selective-detail",action="store_true",help="Only selective runs, with matched boss replays")
    args=p.parse_args()
    if min(args.count,args.workers)<1 or args.start<0 or not args.prefix.isalnum(): p.error("Bad sampling arguments")
    CACHE.mkdir(exist_ok=True,parents=True)
    jobs=[(i//4,args.start+i,min(4,args.count-i),args.prefix,args.godot,args.selective_detail) for i in range(0,args.count,4)]
    if args.selective_detail and args.prefix=="hearts3": p.error("Choose a unique --prefix for detailed sampling")
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        list(pool.map(run,jobs))

