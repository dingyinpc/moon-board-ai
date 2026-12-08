# Third-Party Notices & Asset Provenance

`moon-board-ai` is licensed under the [MIT License](LICENSE). All original source files, evaluation heuristics, scripts, and vector SVG graphics in this repository—including:

- all parametric positional evaluation functions and heuristics across [`games/chess/`](games/chess/eval.mbt), [`games/xiangqi/`](games/xiangqi/eval.mbt), [`games/gomoku/`](games/gomoku/eval.mbt), and [`tools/bots/`](tools/bots/) (original algorithmic implementations authored for this project under MIT; no third-party CC BY-SA piece-square tables such as Chess Programming Wiki tables are included or distributed), and
- all `64x64` Staunton chess piece SVGs, Xiangqi medallions, Gomoku stones, and board grids natively generated in MoonBit in [`bridge/web/assets.mbt`](bridge/web/assets.mbt) (no third-party chess SVG assets such as Wikimedia `Cburnett` graphics are included or distributed)—

are original works authored for `moon-board-ai` under the MIT License.

## 1. Open-Source Dependencies

The following MoonBit community packages are imported via `moon.mod` (`mooncakes.io`) and retain their original upstream licenses:

| Package | Version | License | Upstream Repository | Usage in `moon-board-ai` |
| :--- | :--- | :--- | :--- | :--- |
| `L76148/moonchess` | `0.1.1` | `Apache-2.0` | https://github.com/L76148/moonchess | Chess bitboard state & legal move generation (`games/chess/`) |
| `wbgxiaosu/xiangqi` | `0.2.3` | `Apache-2.0` | https://github.com/wbgxiaosu/xiangqi | Xiangqi board state, move validation & notation (`games/xiangqi/`) |

## 2. Generated Media Assets

The static visual and audio assets under `web/assets/` were generated specifically for `moon-board-ai` during development with zero third-party copyrighted samples and are distributed with the project:

- `web/assets/bg-salon.jpg` — Custom ambient walnut salon backdrop generated via built-in AI image generation (`image-generator`)
- `web/assets/wood-kaya.jpg` — Custom top-down Kaya wood board texture generated via built-in AI image generation (`image-generator`)
- `web/assets/bgm.m4a` — Original 98.4s instrumental background music (`MoonBoard_Salon_Ambient`) generated via **Google Flow Music** (Lyria model, `flow-music` MCP); [`web/audio.js`](web/audio.js) additionally synthesizes all move/capture SFX procedurally via the Web Audio API with zero external audio samples.
