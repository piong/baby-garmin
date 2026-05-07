import base64
import json
import re
import shutil
from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
PISKEL_DIR = ROOT.parent / "Cursor" / "piskel"
TARGET_DIR = ROOT / "resources" / "drawables" / "piskel"
SOURCE_COPY_DIR = ROOT / "assets" / "piskel"
DRAWABLES_XML = ROOT / "resources" / "drawables" / "drawables.xml"
ANIMATIONS_MC = ROOT / "source" / "PiskelAnimations.mc"

SPRITE_SIZE = 48
TARGET_SIZE = 34


def _sanitize_name(name: str) -> str:
    return re.sub(r"[^a-z0-9_]+", "_", name.lower()).strip("_")


def _to_symbol(name: str) -> str:
    return "".join(part.capitalize() for part in name.split("_"))


def _decode_sheet(data_url: str) -> Image.Image:
    payload = data_url.split(",", 1)[1]
    raw = base64.b64decode(payload)
    from io import BytesIO

    return Image.open(BytesIO(raw)).convert("RGBA")


def main() -> None:
    TARGET_DIR.mkdir(parents=True, exist_ok=True)
    SOURCE_COPY_DIR.mkdir(parents=True, exist_ok=True)

    for old in TARGET_DIR.glob("*.png"):
        old.unlink()

    manifest = []
    resource_entries = []
    for piskel_file in sorted(PISKEL_DIR.glob("*.piskel")):
        doc = json.loads(piskel_file.read_text(encoding="utf-8"))
        piskel = doc["piskel"]
        layer_doc = json.loads(piskel["layers"][0])
        chunk = layer_doc["chunks"][0]
        layout = chunk["layout"]
        frame_count = layer_doc["frameCount"]
        fps = piskel.get("fps", 4)

        sheet = _decode_sheet(chunk["base64PNG"])
        base_name = _sanitize_name(piskel_file.stem)

        shutil.copy2(piskel_file, SOURCE_COPY_DIR / piskel_file.name)

        frame_ids = []
        for i in range(frame_count):
            tile_index = layout[i][0]
            left = tile_index * SPRITE_SIZE
            top = 0
            frame = sheet.crop((left, top, left + SPRITE_SIZE, top + SPRITE_SIZE))
            frame = frame.resize((TARGET_SIZE, TARGET_SIZE), Image.Resampling.NEAREST)

            frame_name = f"{base_name}_f{i + 1:02d}.png"
            frame.save(TARGET_DIR / frame_name)
            frame_ids.append(frame_name)
            resource_entries.append((f"{_to_symbol(base_name)}F{i + 1:02d}", f"piskel/{frame_name}"))

        # Hard-duplicate cat frames 1..7 into 8..14 for a longer sequence.
        if base_name == "cat":
            original_count = len(frame_ids)
            for i in range(original_count):
                src_name = frame_ids[i]
                new_index = original_count + i + 1
                new_name = f"{base_name}_f{new_index:02d}.png"
                shutil.copy2(TARGET_DIR / src_name, TARGET_DIR / new_name)
                frame_ids.append(new_name)
                resource_entries.append((f"{_to_symbol(base_name)}F{new_index:02d}", f"piskel/{new_name}"))

        manifest.append(
            {
                "name": base_name,
                "fps": fps,
                "frame_count": len(frame_ids),
                "frames": frame_ids,
            }
        )

    (ROOT / "assets" / "piskel_manifest.json").write_text(
        json.dumps(manifest, indent=2),
        encoding="utf-8",
    )

    drawable_lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<drawables xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="https://developer.garmin.com/downloads/connect-iq/resources.xsd">',
        "",
        '    <bitmap id="LauncherIcon" filename="launcher_icon.svg" dithering="none" />',
        "",
    ]
    for resource_id, filename in resource_entries:
        drawable_lines.append(f'    <bitmap id="{resource_id}" filename="{filename}" />')
    drawable_lines.append("</drawables>")
    DRAWABLES_XML.write_text("\n".join(drawable_lines) + "\n", encoding="utf-8")

    mc_lines = [
        "import Toybox.Lang;",
        "",
        "class PiskelAnimations {",
        "    static function getDefinitions() as Array<Dictionary> {",
        "        return [",
    ]
    for idx, entry in enumerate(manifest):
        trailing = "," if idx < len(manifest) - 1 else ""
        mc_lines.append("            {")
        mc_lines.append(f'                :name => "{entry["name"]}",')
        mc_lines.append(f'                :fps => {entry["fps"]},')
        mc_lines.append("                :frames => [")
        for frame_idx, _ in enumerate(entry["frames"]):
            frame_symbol = f'{_to_symbol(entry["name"])}F{frame_idx + 1:02d}'
            comma = "," if frame_idx < len(entry["frames"]) - 1 else ""
            mc_lines.append(f"                    Rez.Drawables.{frame_symbol}{comma}")
        mc_lines.append("                ]")
        mc_lines.append(f"            }}{trailing}")
    mc_lines.extend(
        [
            "        ];",
            "    }",
            "}",
            "",
        ]
    )
    ANIMATIONS_MC.write_text("\n".join(mc_lines), encoding="utf-8")
    print(f"Imported {len(manifest)} animations")


if __name__ == "__main__":
    main()
