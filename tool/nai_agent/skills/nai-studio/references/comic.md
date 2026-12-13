# Comic Workbench (`comic_*`)

Nine tools expose the full W.O.F Comic Workbench over both external MCP/CLI (`external-mcp.mjs`) and built-in codemode (`mcp__nai_studio__comic_*`). Tools auto-initialize the Comic Workbench even when Studio is open on another page, save atomically to disk, push live updates into the UI, and integrate with the 50-step Undo/Redo stack.

## Conventions & boundaries

- **Coordinates**:
  - Page pixel space `(0, 0)` top-left to `(page.width, page.height)` bottom-right: `ComicPanel.points`, `imageOffset`, `ComicElement.{x,y,width,height}`, `ComicStroke.points`.
  - Bubble local space `0..100`: `tail_tip`, `tail_root_a`, `tail_root_b`, `custom_contours`.
  - Normalized `0..1`: `crop_mask` and template panel polygons.
  - Default layouts: `portrait` (`896x1280`), `landscape` (`1280x896`), `spreadPortrait` (`2560x896`), `spreadLandscape` (`1280x1792`).
- **Colors**: Pass `#RRGGBB`, `#RRGGBBAA`, or a 32-bit ARGB integer (`0xFF111111`). Pass `null` on `tint_color` or `text_bg_color` to clear. Outputs normalize to `#RRGGBB` / `#RRGGBBAA`.
- **Page targeting**: Any page-scoped call accepts optional `page_id`; omit it to act on the active page.
- **Permissions**: Read actions work in `readonly` mode. Destructive actions (`delete_*`, `remove_*`) are `danger` and require explicit approval; they are rejected inside `comic_batch`.
- **Paid generation compliance**: You can inspect `generation_status`, call `recommend_resolution` (pure read), and configure every panel's `gen_config` (prompts, characters, model, sampler, seed, refs), but paid NAI generation itself is always triggered manually by the user inside Studio.

## Tool overview

| Tool | Read actions | Edit / Danger actions |
|---|---|---|
| `comic_state` | `summary`, `list_projects`, `read_project`, `read_page`, `read_panel`, `read_element`, `read_overview`, `generation_status` | `set_view`, `select`, `undo`, `redo`, `save` |
| `comic_project` | `list`, `read` | `create`, `open`, `update`, `import_zip`, `add_page`, `duplicate_page`, `update_page`, `select_page`, `reorder_page`, `set_page_position`, `reset_overview_positions`, `apply_template`, `replace_with_template`, `add_template_overlay`; Danger: `delete_project`, `delete_page` |
| `comic_layer` | `list` | `create`, `update`, `select`, `reorder`, `merge_down`, `add_stroke`, `update_stroke`; Danger: `delete_layer`, `delete_stroke` |
| `comic_panel` | `list`, `read`, `recommend_resolution` | `add_rect`, `add_polygon`, `update`, `transform`, `set_vertex`, `offset_edge`, `split`, `convert_type`, `duplicate`, `reorder`, `set_image`, `fit_image`, `transform_image`, `select_history_image`, `clear_image`, `update_gen_config`, `set_ref_image`, `add_vibe`, `add_precise_ref`, `clear_refs`; Danger: `delete_panel`, `remove_vibe`, `remove_precise_ref` |
| `comic_element` | `list`, `read` | `add_bubble`, `add_text`, `add_sticker`, `update`, `update_bubble_tail`, `update_bubble_contours`, `split_bubble_curve`, `set_bubble_node`, `reset_bubble_contours`, `apply_text_preset`, `duplicate`, `reorder`, `set_layer`; Danger: `delete_element` |
| `comic_color` | `palette`, `sample_pixel` | `apply`, `batch_recolor`, `record_recent`, `set_brush` |
| `comic_assets` | `templates`, `template_detail`, `template_categories`, `fonts`, `text_presets`, `bubble_presets`, `stickers`, `sticker_packs`, `external_sources` | Custom template / category / font / text-preset / sticker management & favorites; Danger: `delete_template`, `delete_template_category`, `delete_custom_font`, `delete_text_preset`, `delete_custom_sticker` |
| `comic_export` | `preview_page` | `export_page_png`, `export_all_zip`, `export_project_zip`, `save_panel_to_gallery` |
| `comic_batch` | — | `execute` (1..64 sequential non-destructive steps + `$ref` + optional `preview_after`) |

## Asset discovery tips

- **Templates (168 built-in + custom)**: `comic_assets(action="templates", query="yonkoma", limit=20)` or filter with `category`, `is_spread`, `has_overlay`, `favorites_only`. Inspect polygons with `template_detail`.
- **Fonts (16 bundled families / 20 files + WOF / custom / system)**: `comic_assets(action="fonts", font_group="manga_dialogue")` (`include_system_fonts` defaults to `false` to keep results compact). Groups: `wof_builtin`, `claude_style` (e.g. `LXGW WenKai Lite`, `Source Serif 4`, `Inter`), `manga_dialogue`, `doujin_sfx`, `cn_kr_modern`, `custom`, `system`.
- **Text style presets (16 built-in + custom)**: `comic_assets(action="text_presets")` — e.g. `jp_classic_mincho_vertical`, `doujin_soft_breath`, `doujin_handwritten_aside`, `doujin_brush_shiver`. Pass `text_preset_id` directly to `add_bubble` / `add_text` or `apply_text_preset`; any explicit typography field passed alongside overrides the preset.
- **Speech bubbles (21 presets)**: `comic_assets(action="bubble_presets")` — `speech`, `speech-right`, `ellipse`, `round-box`, `caption`, `thought`, `cloud`, `shout`, `impact`, `whisper`, `speed`, `electric`, `jaggy-small`, `jaggy-wide`, `vibration`, `mumble`, `announcement`, `whisper-oval`, `burst-fine`, `jagged-star`, `speed-oval`.
- **Stickers (157 built-in, 97 with SVG + custom)**: `comic_assets(action="stickers", pack="01_manga_general", query="集中线", limit=20)`. Packs: `01_manga_general`, `02_manga_monochrome`, `03_mature_effects` (`include_mature=true`), `custom`.

## Recommended end-to-end workflow

1. **Locate artwork**: Use `gallery_query`, `studio_search`, or workspace image paths (`.W.O.F/outputs/...`, `.W.O.F/attachments/...`) to gather `image_id` or `path` inputs.
2. **Create or open project & page**:
   - `comic_project(action="create", title="Episode 01", reading_direction="rtl", layout="portrait")`
   - Add extra pages with `comic_project(action="add_page", layout="portrait", template_id="hero-top")` or change page size/paper color via `update_page`.
3. **Lay out panels**:
   - Apply a template (`apply_template`, `replace_with_template` which preserves existing panel images, or `add_template_overlay`), or draw custom geometry with `comic_panel(action="add_rect" | "add_polygon" | "split" | "set_vertex" | "offset_edge")`.
4. **Bind images & frame each panel**:
   - `comic_panel(action="set_image", panel_id=..., image_id="gallery:123", fit="cover")` (or `path`).
   - Adjust framing with `transform_image(image_offset_x, image_offset_y, image_scale, image_rotation_deg)`.
   - Optionally inspect `recommend_resolution(panel_id=..., prefer_opus_free=true)` and write per-panel NAI prompts/characters/refs via `update_gen_config` so the user can regenerate directly inside Studio.
5. **Color & eyedropper**:
   - Read presets & recent colors with `comic_color(action="palette")`, or sample rendered pixels with `comic_color(action="sample_pixel", points=[{"x":200,"y":200}])`.
   - Recolor individual or all matching targets (`page_background`, `panel_border`, `bubble_fill`, `bubble_stroke`, `text`, `text_stroke`, `text_glow`, `text_bg`, `sticker_tint`, `stroke`) via `apply` or `batch_recolor`.
6. **Add stickers, bubbles & SFX**:
   - Sticker: `comic_element(action="add_sticker", sticker_id="gen_focus_classic", x=40, y=40, width=420, height=420, blend_mode="multiply", tint_color="#111111CC", opacity=0.85)` (or pass `image_id`/`path` to import a custom image sticker).
   - Speech bubble: `comic_element(action="add_bubble", bubble_preset="speech", text="终于赶上了！", text_preset_id="jp_classic_mincho_vertical", font_family="LXGW WenKai Lite", writing_mode="vertical-rl", x=540, y=60, width=220, height=280, tail_tip={"x":20,"y":110})`.
   - SFX text: `comic_element(action="add_text", text="ドォン!!", text_preset_id="doujin_brush_shiver", x=100, y=520, width=320, height=180, rotation_deg=-8)`.
7. **Batch whole-page assembly (`comic_batch`)**:
   Combine up to 64 non-destructive steps in one call with a single final save and optional `preview_after: true`. Reference earlier step outputs via `"$ref:<alias>.<path>"`:
   ```json
   {
     "action": "execute",
     "preview_after": true,
     "preview_scale": 0.5,
     "steps": [
       { "as": "tpl", "tool": "comic_project", "arguments": { "action": "apply_template", "template_id": "hero-top" } },
       { "tool": "comic_panel", "arguments": { "action": "set_image", "panel_id": "$ref:tpl.page.panels[0].id", "image_id": "selected", "fit": "cover" } },
       { "as": "b1", "tool": "comic_element", "arguments": { "action": "add_bubble", "bubble_preset": "speech", "text": "出发吧！", "font_family": "LXGW WenKai Lite", "x": 560, "y": 60, "width": 220, "height": 180 } },
       { "tool": "comic_color", "arguments": { "action": "apply", "target_type": "bubble_stroke", "target_id": "$ref:b1.element.id", "color": "#111111", "stroke_width": 3 } }
     ]
   }
   ```
8. **Render, export & visually inspect**:
   - Fast read-only visual check (no file written): `comic_export(action="preview_page", scale=0.5, include_image=true)`.
   - HD PNG export to `.W.O.F/outputs/`: `comic_export(action="export_page_png", scale=1.0)` (follows `split_spread_on_export` for spread pages). Inspect saved files locally or with `image_read(path=...)`.
   - Full book / archive: `export_all_zip`, `export_project_zip` (`.wofcomic.zip`), or copy a panel image back to W.O.F Gallery via `save_panel_to_gallery`.
   - If a layout tweak goes wrong, revert with `comic_state(action="undo", steps=1)`.

## External CLI & MCP quick usage

- **MCP stdio server** (Claude Code / Codex / Cursor / Antigravity):
  Run `<Studio>/tools/nai-agent/node.exe <Studio>/tools/nai-agent/external-mcp.mjs --client MyAgent` as an MCP stdio server. All 9 `comic_*` tools appear in `tools/list`.
- **CLI (PowerShell — prefer a JSON file for `--args`)**:
  ```powershell
  $node = 'C:\Your Studio\tools\nai-agent\node.exe'
  $mcp  = 'C:\Your Studio\tools\nai-agent\external-mcp.mjs'
  & $node $mcp --list
  & $node $mcp --schema comic_element
  & $node $mcp --client MyAgent --session-file comic-task.json --summary "Comic page layout" --call comic_state --args state.json
  ```
