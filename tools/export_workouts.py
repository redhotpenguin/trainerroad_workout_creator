#!/usr/bin/env python3
"""Export every custom workout in the WorkoutCreator database to portable files.

For each workout this writes:
  <name> (<id>).mrc   the original TrainerRoad/MRC text, verbatim (%FTP based)
  <name> (<id>).zwo   Zwift workout XML (read by Zwift, TrainerDay, MyWhoosh,
                      Golden Cheetah, intervals.icu, Rouvy, ...)
  <name> (<id>).erg   absolute-watt ERG file, only when --ftp is given
and one workouts.json holding every workout's metadata, power points,
named intervals and text cues.

Snippets (WorkoutFileID == -1) are skipped. The database is opened read-only.

Usage:
  tools/export_workouts.py [--db PATH] [--out DIR] [--ftp WATTS]
"""

import argparse
import json
import os
import re
import sqlite3
import sys
from xml.sax.saxutils import escape, quoteattr

DEFAULT_DB = os.path.expanduser(
    "~/Library/Application Support/WorkoutCreator/workouts.sqlite"
)


# --------------------------------------------------------------------------- MRC

def sections(text):
    """Return {SECTION NAME: [lines]} for an MRC document."""
    out, current = {}, None
    for raw in text.splitlines():
        line = raw.strip()
        m = re.fullmatch(r"\[(END )?([A-Z ]+)\]", line, re.IGNORECASE)
        if m:
            current = None if m.group(1) else m.group(2).upper()
            if current:
                out[current] = []
            continue
        if current is not None and line:
            out[current].append(raw.rstrip("\r\n"))
    return out


def parse_mrc(text):
    sec = sections(text)
    points = []  # (seconds, pct_ftp)
    for line in sec.get("COURSE DATA", []):
        parts = line.split()
        if len(parts) >= 2:
            points.append((round(float(parts[0]) * 60), float(parts[1])))

    intervals = []
    for line in sec.get("INTERVAL DATA", []):
        parts = line.split("\t")
        if len(parts) >= 3:
            intervals.append({
                "start": int(float(parts[0])),
                "end": int(float(parts[1])),
                "name": parts[2].strip(),
            })

    cues = []
    for line in sec.get("COURSE TEXT", []):
        parts = line.split("\t")
        if len(parts) >= 2 and parts[1].strip():
            dur = int(float(parts[2])) if len(parts) > 2 and parts[2].strip() else 10
            cues.append({"time": int(float(parts[0])), "text": parts[1].strip(),
                         "duration": dur})
    return points, intervals, cues


def segments(points):
    """Collapse power points into [(start, duration, pct_from, pct_to)]."""
    segs = []
    for (t0, p0), (t1, p1) in zip(points, points[1:]):
        if t1 <= t0:
            continue  # instantaneous step or rounding to zero length
        if segs and p0 == p1:
            s, d, a, b = segs[-1]
            if a == b == p0 and s + d == t0:
                segs[-1] = (s, d + t1 - t0, a, b)
                continue
        segs.append((t0, t1 - t0, p0, p1))
    return segs


# --------------------------------------------------------------------------- writers

def fmt(x):
    return f"{x:.4f}".rstrip("0").rstrip(".")


def to_zwo(w, segs, cues):
    lines = [
        "<workout_file>",
        "    <author>WorkoutCreator export</author>",
        f"    <name>{escape(w['name'])}</name>",
        f"    <description>{escape(w['description'] or '')}</description>",
        "    <sportType>bike</sportType>",
        "    <tags/>",
        "    <workout>",
    ]
    remaining = sorted(cues, key=lambda c: c["time"])
    for i, (start, dur, a, b) in enumerate(segs):
        last = i == len(segs) - 1
        inside = [c for c in remaining
                  if start <= c["time"] < start + dur or (last and c["time"] >= start)]
        remaining = [c for c in remaining if c not in inside]
        if a == b:
            open_tag = f'<SteadyState Duration="{dur}" Power="{fmt(a / 100)}"'
            tag = "SteadyState"
        else:
            open_tag = (f'<Ramp Duration="{dur}" PowerLow="{fmt(a / 100)}" '
                        f'PowerHigh="{fmt(b / 100)}"')
            tag = "Ramp"
        if not inside:
            lines.append(f"        {open_tag}/>")
            continue
        lines.append(f"        {open_tag}>")
        for c in inside:
            lines.append(
                f'            <textevent timeoffset="{max(0, c["time"] - start)}" '
                f'message={quoteattr(c["text"])} duration="{c["duration"]}"/>')
        lines.append(f"        </{tag}>")
    lines += ["    </workout>", "</workout_file>", ""]
    return "\n".join(lines)


def to_erg(w, points, intervals, cues, ftp):
    out = [
        "[COURSE HEADER]",
        "VERSION = 2",
        "UNITS = ENGLISH",
        f"DESCRIPTION = {w['name']}",
        f"FILE NAME = {w['name']}.erg",
        f"FTP = {ftp}",
        "MINUTES WATTS",
        "[END COURSE HEADER]",
        "[COURSE DATA]",
    ]
    out += [f"{fmt(t / 60)}\t{round(p * ftp / 100)}" for t, p in points]
    out.append("[END COURSE DATA]")
    if cues:
        out.append("[COURSE TEXT]")
        out += [f"{c['time']}\t{c['text']}\t{c['duration']}" for c in cues]
        out.append("[END COURSE TEXT]")
    return "\n".join(out) + "\n"


def safe_name(name, wid):
    base = re.sub(r'[\\/:*?"<>|]+', "-", name or "Untitled").strip() or "Untitled"
    return f"{base} ({wid})"


# --------------------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", default=DEFAULT_DB)
    ap.add_argument("--out", default="export")
    ap.add_argument("--ftp", type=int, help="also write .erg files in watts at this FTP")
    args = ap.parse_args()

    con = sqlite3.connect(f"file:{args.db}?mode=ro", uri=True)
    con.row_factory = sqlite3.Row
    rows = con.execute(
        "SELECT * FROM workoutFile WHERE WorkoutFileID != -1 ORDER BY Name, WorkoutFileID"
    ).fetchall()

    for sub in ("mrc", "zwo") + (("erg",) if args.ftp else ()):
        os.makedirs(os.path.join(args.out, sub), exist_ok=True)

    catalog = []
    for r in rows:
        text = r["FileContents"] or ""
        points, intervals, cues = parse_mrc(text)
        segs = segments(points)
        w = {
            "id": r["WorkoutFileID"],
            "name": r["Name"],
            "description": r["Description"],
            "goals": r["Goals"],
            "durationSeconds": points[-1][0] if points else 0,
            "tss": r["TSS"],
            "intensityFactor": r["IntensityFactor"],
            "memberId": r["MemberID"],
            "createdDate": r["CreatedDate"],
            "lastUpdate": r["LastUpdate"],
            "isDirty": bool(r["IsDirty"]),
        }
        stem = safe_name(r["Name"], r["WorkoutFileID"])
        with open(os.path.join(args.out, "mrc", stem + ".mrc"), "w") as f:
            f.write(text)
        with open(os.path.join(args.out, "zwo", stem + ".zwo"), "w") as f:
            f.write(to_zwo(w, segs, cues))
        if args.ftp:
            with open(os.path.join(args.out, "erg", stem + ".erg"), "w") as f:
                f.write(to_erg(w, points, intervals, cues, args.ftp))

        catalog.append({
            **w,
            "file": stem,
            "points": [{"seconds": t, "pctFTP": p} for t, p in points],
            "segments": [{"start": s, "duration": d, "pctFrom": a, "pctTo": b}
                         for s, d, a, b in segs],
            "intervals": intervals,
            "cues": cues,
            "mrc": text,
        })
        print(f"  {stem}: {len(segs)} segments, {len(intervals)} intervals, "
              f"{len(cues)} cues, {w['durationSeconds'] // 60} min")

    with open(os.path.join(args.out, "workouts.json"), "w") as f:
        json.dump(catalog, f, indent=2, ensure_ascii=False)
    print(f"Exported {len(catalog)} workouts to {os.path.abspath(args.out)}",
          file=sys.stderr)


if __name__ == "__main__":
    main()
