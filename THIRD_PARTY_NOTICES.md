# Third-Party Notices & Asset Provenance

`moon-board-ai` is licensed under the [MIT License](LICENSE). All original source files, scripts, and vector SVG graphics in this repository—including all `64x64` Staunton chess piece SVGs, Xiangqi medallions, and Gomoku stones in [`web/pieces.js`](web/pieces.js)—are original works authored for this project under the MIT License (no third-party chess SVG assets such as Wikimedia `Cburnett` graphics are included or distributed).

## 1. Open-Source Dependencies

The following MoonBit community packages are imported via `moon.mod` (`mooncakes.io`) and retain their original upstream licenses:

| Package | Version | License | Upstream Repository | Usage in `moon-board-ai` |
| :--- | :--- | :--- | :--- | :--- |
| `L76148/moonchess` | `0.1.1` | `Apache-2.0` | https://github.com/L76148/moonchess | Chess bitboard state & legal move generation (`games/chess/`) |
| `wbgxiaosu/xiangqi` | `0.2.3` | `Apache-2.0` | https://github.com/wbgxiaosu/xiangqi | Xiangqi board state, move validation & notation (`games/xiangqi/`) |

## 2. Generated Media Assets

The static visual and audio assets under `web/assets/` were generated specifically for `moon-board-ai` with zero third-party copyrighted samples and are distributed with the project:

- `web/assets/bg-salon.jpg` — AI-generated ambient salon backdrop illustration
- `web/assets/wood-kaya.jpg` — AI-generated Kaya wood board texture
- `web/assets/bgm.m4a` — AI-generated instrumental background music loop (`web/audio.js` also provides procedural Web Audio API sound effects with zero external samples)
