// App-owned bridge host (Swift <-> Remotion Player). The app refreshes
// this file from Templates/shared on rebuild; add a "custom-player-host"
// comment to opt out and keep a hand-customised version.
import React, { useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Player, PlayerRef } from '@remotion/player';
import { DynamicComposition, DynamicProjectProps } from './DynamicComposition';
import defaultProjectData from './projectData.json';

type InteractionMode = 'drag' | 'select';

type MarqueeBox = {
  x: number;
  y: number;
  width: number;
  height: number;
};

declare global {
  interface Window {
    updateProject?: (jsonStr: string) => void;
    seekToFrame?: (frame: number) => void;
    setPlaying?: (playing: boolean) => void;
    setInteractionMode?: (mode: InteractionMode) => void;
    clearSelection?: () => void;
    __PENDING_PROJECT__?: DynamicProjectProps;
    __PENDING_FRAME__?: number;
    __PENDING_MODE__?: InteractionMode;
    __PENDING_PLAYING__?: boolean;
    webkit?: {
      messageHandlers?: {
        remotionBridge?: {
          postMessage: (msg: unknown) => void;
        };
      };
    };
  }
}

// Register bridge handlers immediately at module evaluation time so early Swift evaluateJavaScript calls are never dropped
let applyProjectFn: ((p: DynamicProjectProps) => void) | null = null;
let applyFrameFn: ((f: number) => void) | null = null;
let applyPlayingFn: ((p: boolean) => void) | null = null;
let applyModeFn: ((m: InteractionMode) => void) | null = null;
let applyClearSelFn: (() => void) | null = null;

window.updateProject = (jsonStr: string) => {
  try {
    const parsed = JSON.parse(jsonStr) as DynamicProjectProps;
    window.__PENDING_PROJECT__ = parsed;
    if (applyProjectFn) applyProjectFn(parsed);
  } catch (e) {
    console.error('Failed to parse project JSON:', e);
  }
};

window.seekToFrame = (frame: number) => {
  const clamped = Math.max(0, Math.round(frame));
  window.__PENDING_FRAME__ = clamped;
  if (applyFrameFn) applyFrameFn(clamped);
};

window.setPlaying = (playing: boolean) => {
  // Store it like project/frame/mode: a Play command that arrives
  // before React mounts (or before the Player ref exists) must not
  // be silently dropped — that desynced Swift (playing) from the
  // player (paused) and froze the timeline playhead.
  window.__PENDING_PLAYING__ = playing;
  if (applyPlayingFn) applyPlayingFn(playing);
};

const postToSwift = (msg: Record<string, unknown>) => {
  window.webkit?.messageHandlers?.remotionBridge?.postMessage(msg);
};

window.addEventListener('error', (e) => {
  postToSwift({ type: 'playerError', message: String(e.message || 'unknown error').slice(0, 200) });
});

window.setInteractionMode = (nextMode: InteractionMode) => {
  window.__PENDING_MODE__ = nextMode;
  if (applyModeFn) applyModeFn(nextMode);
};

window.clearSelection = () => {
  if (applyClearSelFn) applyClearSelFn();
};

const computeTotalFrames = (props: DynamicProjectProps): number => {
  if (!props.scenes || props.scenes.length === 0) return 300;
  const raw = props.scenes.reduce((acc, s) => acc + Math.max(30, s.durationFrames), 0);
  const overlap = props.scenes.slice(1).reduce((acc, s) => {
    if (s.transitionIn && s.transitionIn.type !== 'none') {
      return acc + Math.max(0, s.transitionIn.durationFrames);
    }
    return acc;
  }, 0);
  return Math.max(60, raw - overlap);
};

const EMPTY_FALLBACK: DynamicProjectProps = {
  ...(defaultProjectData as unknown as DynamicProjectProps),
  scenes: [],
  audioTracks: [],
};

const PlayerHostApp: React.FC = () => {
  const [project, setProject] = useState<DynamicProjectProps>(
    () => window.__PENDING_PROJECT__ ?? EMPTY_FALLBACK
  );
  const [mode, setMode] = useState<InteractionMode>(() => window.__PENDING_MODE__ ?? 'drag');
  const [marqueePx, setMarqueePx] = useState<MarqueeBox | null>(null);
  const [marqueeComp, setMarqueeComp] = useState<MarqueeBox | null>(null);

  const playerRef = useRef<PlayerRef>(null);
  const containerRef = useRef<HTMLDivElement>(null);
  const currentFrameRef = useRef<number>(window.__PENDING_FRAME__ ?? 0);

  const dragRef = useRef<{
    el: HTMLElement;
    sceneId: string;
    elementId: string;
    startMouseX: number;
    startMouseY: number;
    origX: number;
    origY: number;
    scale: number;
    currentX: number;
    currentY: number;
  } | null>(null);

  const selectRef = useRef<{
    startClientX: number;
    startClientY: number;
    containerRect: DOMRect;
    scale: number;
    boxPx: MarqueeBox;
  } | null>(null);

  // Desired state from Swift vs actual Player state. They desync when
  // a command lands before mount, the ref is not set yet, or the
  // browser blocks audio playback; reconcile() closes the gap and a
  // short interval keeps retrying while playback is wanted.
  const desiredPlayingRef = useRef<boolean>(window.__PENDING_PLAYING__ ?? false);
  const detachPlayerListenersRef = useRef<(() => void) | null>(null);

  const reconcilePlaying = () => {
    const player = playerRef.current;
    if (!player) return;
    try {
      if (desiredPlayingRef.current && !player.isPlaying()) {
        player.play();
      } else if (!desiredPlayingRef.current && player.isPlaying()) {
        player.pause();
      }
    } catch (err) {
      postToSwift({ type: 'playerError', message: String(err).slice(0, 200) });
    }
  };

  // Callback ref: listeners attach to the actual Player instance
  // whenever it (re)mounts, instead of once in an effect that may
  // run while the ref is still null (no frameupdate = frozen playhead).
  const setPlayerRef = (player: PlayerRef | null) => {
    if (detachPlayerListenersRef.current) {
      detachPlayerListenersRef.current();
      detachPlayerListenersRef.current = null;
    }
    playerRef.current = player;
    if (!player) return;

    const onFrameUpdate = (e: { detail: { frame: number } }) => {
      currentFrameRef.current = e.detail.frame;
      postToSwift({ type: 'frameUpdate', frame: e.detail.frame });
    };
    const onPlay = () => postToSwift({ type: 'playbackState', playing: true, ended: false });
    const onPause = () => postToSwift({ type: 'playbackState', playing: false, ended: false });
    const onEnded = () => {
      desiredPlayingRef.current = false;
      window.__PENDING_PLAYING__ = false;
      postToSwift({ type: 'playbackState', playing: false, ended: true });
    };

    player.addEventListener('frameupdate', onFrameUpdate);
    player.addEventListener('play', onPlay);
    player.addEventListener('pause', onPause);
    player.addEventListener('ended', onEnded);
    detachPlayerListenersRef.current = () => {
      player.removeEventListener('frameupdate', onFrameUpdate);
      player.removeEventListener('play', onPlay);
      player.removeEventListener('pause', onPause);
      player.removeEventListener('ended', onEnded);
    };

    if (typeof window.__PENDING_FRAME__ === 'number' && !desiredPlayingRef.current) {
      player.seekTo(window.__PENDING_FRAME__);
    }
    reconcilePlaying();
  };

  useEffect(() => {
    applyProjectFn = (p) => setProject(p);
    applyFrameFn = (f) => {
      currentFrameRef.current = f;
      playerRef.current?.seekTo(f);
    };
    applyPlayingFn = (playing) => {
      desiredPlayingRef.current = playing;
      reconcilePlaying();
    };
    applyModeFn = (m) => setMode(m);
    applyClearSelFn = () => {
      setMarqueePx(null);
      setMarqueeComp(null);
    };

    if (window.__PENDING_PROJECT__) {
      setProject(window.__PENDING_PROJECT__);
    }
    if (typeof window.__PENDING_FRAME__ === 'number' && !desiredPlayingRef.current) {
      playerRef.current?.seekTo(window.__PENDING_FRAME__);
    }
    // A Play pressed before mount is pending, not lost.
    reconcilePlaying();

    // Notify Swift that React mounted and handlers are live
    postToSwift({ type: 'playerReady' });

    // While playback is wanted but the Player is not actually
    // playing (blocked audio, late ref, dropped command), keep
    // nudging it. Swift's watchdog bounds the total wait and
    // surfaces a stall instead of freezing silently.
    const reconcileTimer = window.setInterval(() => {
      if (desiredPlayingRef.current) reconcilePlaying();
    }, 300);

    return () => {
      window.clearInterval(reconcileTimer);
      applyProjectFn = null;
      applyFrameFn = null;
      applyPlayingFn = null;
      applyModeFn = null;
      applyClearSelFn = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;

    const onPointerDown = (e: PointerEvent) => {
      const useSelect = mode === 'select' || e.shiftKey;
      const containerRect = container.getBoundingClientRect();
      const compWidth = project.composition.width || 720;
      const scale = containerRect.width > 0 ? containerRect.width / compWidth : 1;

      if (useSelect) {
        e.preventDefault();
        e.stopPropagation();

        const startX = Math.max(0, Math.min(containerRect.width, e.clientX - containerRect.left));
        const startY = Math.max(0, Math.min(containerRect.height, e.clientY - containerRect.top));
        const initialBox = { x: startX, y: startY, width: 0, height: 0 };

        selectRef.current = {
          startClientX: e.clientX,
          startClientY: e.clientY,
          containerRect,
          scale,
          boxPx: initialBox,
        };
        setMarqueePx(initialBox);
        setMarqueeComp({
          x: Math.round(startX / scale),
          y: Math.round(startY / scale),
          width: 0,
          height: 0,
        });
        return;
      }

      const target = (e.target as HTMLElement)?.closest('[data-drag-id]') as HTMLElement | null;
      if (!target) return;

      const sceneId = target.getAttribute('data-scene-id') || '';
      const elementId = target.getAttribute('data-drag-id') || '';
      if (!sceneId || !elementId) return;

      e.preventDefault();
      e.stopPropagation();

      const origX = parseFloat(target.getAttribute('data-offset-x') || '0') || 0;
      const origY = parseFloat(target.getAttribute('data-offset-y') || '0') || 0;

      target.style.outline = '2px dashed #8CE62E';
      target.style.outlineOffset = '4px';

      dragRef.current = {
        el: target,
        sceneId,
        elementId,
        startMouseX: e.clientX,
        startMouseY: e.clientY,
        origX,
        origY,
        scale,
        currentX: origX,
        currentY: origY,
      };
    };

    const onPointerMove = (e: PointerEvent) => {
      const sel = selectRef.current;
      if (sel) {
        const curX = Math.max(0, Math.min(sel.containerRect.width, e.clientX - sel.containerRect.left));
        const curY = Math.max(0, Math.min(sel.containerRect.height, e.clientY - sel.containerRect.top));
        const startX = Math.max(0, Math.min(sel.containerRect.width, sel.startClientX - sel.containerRect.left));
        const startY = Math.max(0, Math.min(sel.containerRect.height, sel.startClientY - sel.containerRect.top));

        const boxPx: MarqueeBox = {
          x: Math.min(startX, curX),
          y: Math.min(startY, curY),
          width: Math.abs(curX - startX),
          height: Math.abs(curY - startY),
        };
        sel.boxPx = boxPx;
        setMarqueePx(boxPx);
        setMarqueeComp({
          x: Math.round(boxPx.x / sel.scale),
          y: Math.round(boxPx.y / sel.scale),
          width: Math.round(boxPx.width / sel.scale),
          height: Math.round(boxPx.height / sel.scale),
        });
        return;
      }

      const d = dragRef.current;
      if (!d) return;
      const dx = (e.clientX - d.startMouseX) / d.scale;
      const dy = (e.clientY - d.startMouseY) / d.scale;
      d.currentX = Math.round(d.origX + dx);
      d.currentY = Math.round(d.origY + dy);
      d.el.style.transform = `translate(${d.currentX}px, ${d.currentY}px)`;
    };

    const onPointerUp = () => {
      const sel = selectRef.current;
      if (sel) {
        selectRef.current = null;
        const box = sel.boxPx;
        const hitPad = box.width < 6 && box.height < 6 ? 8 : 0;
        const selLeft = sel.containerRect.left + box.x - hitPad;
        const selRight = sel.containerRect.left + box.x + box.width + hitPad;
        const selTop = sel.containerRect.top + box.y - hitPad;
        const selBottom = sel.containerRect.top + box.y + box.height + hitPad;

        const nodes = Array.from(container.querySelectorAll('[data-drag-id]')) as HTMLElement[];
        const matchedElements: Array<{
          elementId: string;
          text: string;
          rect: MarqueeBox;
          offset: { x: number; y: number };
        }> = [];
        let primarySceneId = '';

        for (const node of nodes) {
          const r = node.getBoundingClientRect();
          if (r.width === 0 && r.height === 0) continue;

          const intersects =
            r.left <= selRight &&
            r.right >= selLeft &&
            r.top <= selBottom &&
            r.bottom >= selTop;

          if (intersects) {
            const sId = node.getAttribute('data-scene-id') || '';
            const elId = node.getAttribute('data-drag-id') || '';
            if (!primarySceneId && sId) primarySceneId = sId;

            const offX = parseFloat(node.getAttribute('data-offset-x') || '0') || 0;
            const offY = parseFloat(node.getAttribute('data-offset-y') || '0') || 0;

            matchedElements.push({
              elementId: elId,
              text: (node.innerText || node.textContent || '').trim().slice(0, 140),
              rect: {
                x: Math.round((r.left - sel.containerRect.left) / sel.scale),
                y: Math.round((r.top - sel.containerRect.top) / sel.scale),
                width: Math.round(r.width / sel.scale),
                height: Math.round(r.height / sel.scale),
              },
              offset: { x: offX, y: offY },
            });
          }
        }

        const regionComp: MarqueeBox = {
          x: Math.round(box.x / sel.scale),
          y: Math.round(box.y / sel.scale),
          width: Math.round(box.width / sel.scale),
          height: Math.round(box.height / sel.scale),
        };

        window.webkit?.messageHandlers?.remotionBridge?.postMessage({
          type: 'areaSelected',
          frame: currentFrameRef.current,
          sceneId: primarySceneId,
          region: regionComp,
          elements: matchedElements,
        });
        return;
      }

      const d = dragRef.current;
      if (!d) return;
      d.el.style.outline = '';
      d.el.style.outlineOffset = '';
      dragRef.current = null;

      window.webkit?.messageHandlers?.remotionBridge?.postMessage({
        type: 'elementMoved',
        sceneId: d.sceneId,
        elementId: d.elementId,
        x: d.currentX,
        y: d.currentY,
      });
    };

    container.addEventListener('pointerdown', onPointerDown, true);
    window.addEventListener('pointermove', onPointerMove);
    window.addEventListener('pointerup', onPointerUp);

    return () => {
      container.removeEventListener('pointerdown', onPointerDown, true);
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerup', onPointerUp);
    };
  }, [mode, project.composition.width]);

  const totalFrames = computeTotalFrames(project);

  return (
    <div
      style={{
        width: '100vw',
        height: '100vh',
        margin: 0,
        padding: 0,
        backgroundColor: '#0C0F0D',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        overflow: 'hidden',
        userSelect: 'none',
      }}
    >
      <div
        ref={containerRef}
        style={{
          position: 'relative',
          height: '100%',
          maxWidth: '100%',
          aspectRatio: `${project.composition.width || 720} / ${project.composition.height || 1280}`,
          borderRadius: 12,
          overflow: 'hidden',
          boxShadow: '0 24px 64px rgba(0,0,0,0.65)',
          cursor: mode === 'select' ? 'crosshair' : 'default',
        }}
      >
        <Player
          ref={setPlayerRef}
          component={DynamicComposition}
          inputProps={project}
          durationInFrames={totalFrames}
          fps={project.composition.fps || 60}
          compositionWidth={project.composition.width || 720}
          compositionHeight={project.composition.height || 1280}
          style={{ width: '100%', height: '100%' }}
          controls={false}
          loop
        />

        {marqueePx && (
          <div
            style={{
              position: 'absolute',
              left: marqueePx.x,
              top: marqueePx.y,
              width: Math.max(4, marqueePx.width),
              height: Math.max(4, marqueePx.height),
              border: '2px dashed #8CE62E',
              backgroundColor: 'rgba(140, 230, 46, 0.16)',
              boxShadow: '0 0 0 1px rgba(6, 35, 17, 0.5), 0 0 24px rgba(140, 230, 46, 0.35)',
              pointerEvents: 'none',
              zIndex: 9999,
            }}
          >
            {marqueeComp && (
              <div
                style={{
                  position: 'absolute',
                  top: -24,
                  left: 0,
                  backgroundColor: '#062311',
                  color: '#A3F745',
                  border: '1px solid #8CE62E',
                  borderRadius: 6,
                  padding: '2px 7px',
                  fontSize: 11,
                  fontFamily: 'monospace',
                  fontWeight: 700,
                  whiteSpace: 'nowrap',
                }}
              >
                {marqueeComp.width}×{marqueeComp.height} @ ({marqueeComp.x},{marqueeComp.y})
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
};

const rootEl = document.getElementById('root');
if (rootEl) {
  createRoot(rootEl).render(<PlayerHostApp />);
}
