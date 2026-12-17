// Procedural Web Audio API Foley SFX + Ambient BGM Controller for moon-board-ai
// Zero external copyrighted sound files required for SFX; supports optional generated BGM track (./assets/bgm.mp3 or .m4a).

class SoundEngine {
  constructor() {
    this.ctx = null;
    this.sfxEnabled = true;
    this.bgmEnabled = false;
    this.bgmAudio = null;
    this.ambientNodes = null;
    this.hasBgmFile = false;
    this._bgmPendingUnlock = false;
    this._unlockHandler = null;
  }

  ensureContext() {
    if (!this.ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (AC) this.ctx = new AC();
    }
    if (this.ctx && this.ctx.state === "suspended") {
      this.ctx.resume().catch(() => {});
    }
    return this.ctx;
  }

  setSfxEnabled(on) {
    this.sfxEnabled = Boolean(on);
  }

  // Soft selection click
  playSelect() {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = "triangle";
    osc.frequency.setValueAtTime(680, t);
    osc.frequency.exponentialRampToValueAtTime(420, t + 0.04);
    gain.gain.setValueAtTime(0.08, t);
    gain.gain.exponentialRampToValueAtTime(0.001, t + 0.045);
    osc.connect(gain).connect(ctx.destination);
    osc.start(t);
    osc.stop(t + 0.05);
  }

  // Differentiated piece placement SFX per game
  playMove(gameKind = "chess") {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;

    if (gameKind === "gomoku") {
      // Crisp slate/shell stone snap onto kaya wood
      this._noiseBurst(ctx, t, 0.025, 2800, 1.8, 0.24);
      this._tone(ctx, t, "sine", 1450, 520, 0.055, 0.16);
      this._tone(ctx, t, "triangle", 320, 140, 0.06, 0.14);
    } else if (gameKind === "xiangqi") {
      // Heavy carved wooden disc slap onto hollow wood board
      this._noiseBurst(ctx, t, 0.045, 950, 1.2, 0.32);
      this._tone(ctx, t, "triangle", 260, 95, 0.095, 0.28);
      this._tone(ctx, t + 0.008, "sine", 540, 210, 0.05, 0.12);
    } else {
      // Refined weighted wooden Staunton piece set-down
      this._noiseBurst(ctx, t, 0.032, 1400, 1.4, 0.24);
      this._tone(ctx, t, "triangle", 310, 115, 0.075, 0.22);
      this._tone(ctx, t, "sine", 780, 320, 0.035, 0.09);
    }
  }

  // Punchy capture impact SFX
  playCapture(gameKind = "chess") {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;

    // Initial clash + weighted settle
    this._noiseBurst(ctx, t, 0.055, gameKind === "xiangqi" ? 1100 : 1900, 1.1, 0.42);
    this._tone(ctx, t, "sawtooth", 240, 72, 0.11, 0.22);
    this._tone(ctx, t + 0.015, "triangle", 620, 180, 0.07, 0.18);
    this._noiseBurst(ctx, t + 0.04, 0.03, 900, 1.5, 0.18);
  }

  // Castling: crisp two-step wooden double-tap
  playCastle() {
    if (!this.sfxEnabled) return;
    this.playMove("chess");
    setTimeout(() => this.playMove("chess"), 115);
  }

  // Promotion: bright ascending triad chime
  playPromote() {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;
    [523.25, 659.25, 783.99, 1046.5].forEach((freq, i) => {
      this._tone(ctx, t + i * 0.055, "triangle", freq, freq, 0.18, 0.12);
    });
  }

  // Check warning: taut metallic / gong accent
  playCheck(gameKind = "chess") {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;
    if (gameKind === "xiangqi") {
      // Resonant bronze gong accent
      this._tone(ctx, t, "sine", 440, 425, 0.32, 0.18);
      this._tone(ctx, t, "triangle", 660, 635, 0.26, 0.12);
    } else {
      this._tone(ctx, t, "triangle", 880, 620, 0.14, 0.16);
      this._tone(ctx, t + 0.06, "sine", 587.3, 440, 0.16, 0.12);
    }
  }

  // Undo / Reset soft swoosh
  playUndo() {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;
    this._tone(ctx, t, "sine", 420, 260, 0.08, 0.1);
  }

  // End-of-game cadence
  playGameOver(outcome) {
    if (!this.sfxEnabled) return;
    const ctx = this.ensureContext();
    if (!ctx) return;
    const t = ctx.currentTime;
    const notes =
      outcome === "Draw"
        ? [440, 493.88, 440]
        : [392.0, 493.88, 587.33, 783.99];
    notes.forEach((f, idx) => {
      this._tone(ctx, t + idx * 0.1, "triangle", f, f, 0.35, 0.14);
    });
  }

  _clearPendingUnlock() {
    this._bgmPendingUnlock = false;
    if (this._unlockHandler) {
      window.removeEventListener("pointerdown", this._unlockHandler, true);
      window.removeEventListener("keydown", this._unlockHandler, true);
      this._unlockHandler = null;
    }
  }

  _armAutoplayUnlock() {
    if (this._unlockHandler) return;
    this._bgmPendingUnlock = true;
    this._unlockHandler = (e) => {
      if (e?.target?.closest?.("#btn-bgm-toggle")) return;
      if (!this.bgmEnabled) {
        this._clearPendingUnlock();
        return;
      }
      this._clearPendingUnlock();
      this.ensureContext();
      if (this.bgmAudio) {
        this.bgmAudio.play().catch(() => {});
      } else if (!this.ambientNodes) {
        this._startAmbientSynth();
      }
    };
    window.addEventListener("pointerdown", this._unlockHandler, true);
    window.addEventListener("keydown", this._unlockHandler, true);
  }

  async toggleBgm() {
    if (this.bgmEnabled) {
      this.stopBgm();
      return false;
    }
    return await this.startBgm();
  }

  async startBgm() {
    this.ensureContext();
    this._clearPendingUnlock();
    // Load bundled generated ambient BGM track first (zero 404 noise)
    const urls = ["./assets/bgm.m4a", "./assets/bgm.mp3", "./assets/bgm.wav"];
    if (!this.bgmAudio) {
      for (const url of urls) {
        try {
          const res = await fetch(url, { method: "HEAD" });
          if (res.ok) {
            this.bgmAudio = new Audio(url);
            this.bgmAudio.loop = true;
            this.bgmAudio.volume = 0.28;
            this.hasBgmFile = true;
            break;
          }
        } catch (_) {
          // try next
        }
      }
    }

    if (this.bgmAudio) {
      this.bgmEnabled = true;
      try {
        await this.bgmAudio.play();
      } catch (_) {
        // Browser blocked autoplay before first gesture — resume seamlessly on first interaction
        this._armAutoplayUnlock();
      }
      return true;
    }

    // Gentle Web Audio ambient salon pentatonic pad fallback if no audio file is present
    this.bgmEnabled = true;
    if (this.ctx && this.ctx.state === "suspended") {
      this._armAutoplayUnlock();
    } else {
      this._startAmbientSynth();
    }
    return true;
  }

  stopBgm() {
    this.bgmEnabled = false;
    this._clearPendingUnlock();
    if (this.bgmAudio) {
      this.bgmAudio.pause();
    }
    if (this.ambientNodes) {
      clearInterval(this.ambientNodes.timer);
      try {
        this.ambientNodes.master.gain.setTargetAtTime(0.0001, this.ctx.currentTime, 0.15);
      } catch (_) {}
      this.ambientNodes = null;
    }
  }

  _startAmbientSynth() {
    const ctx = this.ensureContext();
    if (!ctx) return;
    const master = ctx.createGain();
    master.gain.value = 0.045;
    master.connect(ctx.destination);
    // Warm pentatonic salon harp/piano notes (C4 D4 E4 G4 A4 C5 D5 E5)
    const scale = [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 587.33, 659.25];
    let step = 0;
    const playNote = () => {
      if (!this.bgmEnabled) return;
      const t = ctx.currentTime;
      const freq = scale[(step * 3 + (step % 5)) % scale.length];
      step += 1;
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = "sine";
      osc.frequency.setValueAtTime(freq, t);
      g.gain.setValueAtTime(0.001, t);
      g.gain.linearRampToValueAtTime(0.45, t + 0.12);
      g.gain.exponentialRampToValueAtTime(0.001, t + 2.4);
      osc.connect(g).connect(master);
      osc.start(t);
      osc.stop(t + 2.5);
    };
    playNote();
    const timer = setInterval(playNote, 1900);
    this.ambientNodes = { master, timer };
  }

  _tone(ctx, start, type, f0, f1, dur, vol) {
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(f0, start);
    if (f1 !== f0) {
      osc.frequency.exponentialRampToValueAtTime(Math.max(20, f1), start + dur);
    }
    gain.gain.setValueAtTime(vol, start);
    gain.gain.exponentialRampToValueAtTime(0.0008, start + dur);
    osc.connect(gain).connect(ctx.destination);
    osc.start(start);
    osc.stop(start + dur + 0.01);
  }

  _noiseBurst(ctx, start, dur, centerFreq, q, vol) {
    const len = Math.max(1, Math.floor(ctx.sampleRate * dur));
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      data[i] = (Math.random() * 2 - 1) * Math.exp(-i / (len * 0.35));
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const filter = ctx.createBiquadFilter();
    filter.type = "bandpass";
    filter.frequency.setValueAtTime(centerFreq, start);
    filter.Q.setValueAtTime(q, start);
    const gain = ctx.createGain();
    gain.gain.setValueAtTime(vol, start);
    gain.gain.exponentialRampToValueAtTime(0.001, start + dur);
    src.connect(filter).connect(gain).connect(ctx.destination);
    src.start(start);
  }
}

export const soundEngine = new SoundEngine();
