import React from 'react';
import { Easing, interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import { COLORS, FONT_FAMILY } from '../theme';
import { TrendingUp, Search, Globe, Target } from 'lucide-react';

type SeoDashboardMockupProps = {
  brandName: string;
  mode?: 'dark' | 'light';
  animateChart?: boolean;
};

const TRAFFIC_POINTS = [
  { x: 0, y: 120 },
  { x: 65, y: 112 },
  { x: 130, y: 102 },
  { x: 195, y: 84 },
  { x: 260, y: 68 },
  { x: 325, y: 42 },
  { x: 390, y: 18 },
];

export const SeoDashboardMockup: React.FC<SeoDashboardMockupProps> = ({
  brandName,
  mode = 'dark',
  animateChart = true,
}) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();

  const isDark = mode === 'dark';
  const bg = isDark ? '#0D1310' : '#FFFFFF';
  const cardBg = isDark ? '#141D18' : '#F6F9F4';
  const border = isDark ? 'rgba(255,255,255,0.09)' : 'rgba(17,24,28,0.08)';
  const textMain = isDark ? '#FFFFFF' : '#11181C';
  const textSub = isDark ? '#8EA396' : '#5B676D';

  const chartProgress = animateChart
    ? interpolate(frame, [0.15 * fps, 1.75 * fps], [0, 1], {
        extrapolateLeft: 'clamp',
        extrapolateRight: 'clamp',
        easing: Easing.out(Easing.cubic),
      })
    : 1;

  const countProgress = animateChart
    ? interpolate(frame, [0.1 * fps, 1.5 * fps], [0, 1], {
        extrapolateLeft: 'clamp',
        extrapolateRight: 'clamp',
        easing: Easing.out(Easing.cubic),
      })
    : 1;

  const trafficVal = (142.8 * countProgress).toFixed(1);
  const kwVal = Math.round(148 * countProgress);
  const drVal = Math.round(74 * countProgress);
  const leadsVal = Math.round(412 * countProgress);

  const linePath = TRAFFIC_POINTS.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p.x} ${p.y}`).join(' ');
  const areaPath = `${linePath} L 390 140 L 0 140 Z`;

  const donutRadius = 38;
  const donutCircumference = 2 * Math.PI * donutRadius;
  const organicSegment = 0.72 * donutCircumference;
  const donutOffset = interpolate(chartProgress, [0, 1], [organicSegment, 0]);

  const pulseDot = 1 + Math.sin((frame / fps) * 6) * 0.25;

  return (
    <div
      style={{
        width: 820,
        borderRadius: 24,
        backgroundColor: bg,
        border: `1.5px solid ${border}`,
        boxShadow: isDark
          ? '0 32px 90px rgba(0, 0, 0, 0.6), 0 0 0 1px rgba(140, 230, 46, 0.12)'
          : '0 28px 70px rgba(17, 24, 28, 0.14)',
        padding: 24,
        fontFamily: FONT_FAMILY,
        color: textMain,
        display: 'flex',
        flexDirection: 'column',
        gap: 18,
      }}
    >
      {/* Top Header */}
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <div
            style={{
              width: 30,
              height: 30,
              borderRadius: 8,
              backgroundColor: COLORS.limePrimary,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            <TrendingUp size={18} color="#062311" strokeWidth={2.8} />
          </div>
          <span style={{ fontWeight: 700, fontSize: 18 }}>{brandName} Console</span>
        </div>
        <div style={{ display: 'flex', gap: 8 }}>
          <div
            style={{
              padding: '5px 12px',
              borderRadius: 999,
              backgroundColor: COLORS.limeSoft,
              color: isDark ? COLORS.limeBright : '#2E6B05',
              fontSize: 12,
              fontWeight: 700,
              display: 'flex',
              alignItems: 'center',
              gap: 6,
            }}
          >
            <span
              style={{
                width: 7,
                height: 7,
                borderRadius: '50%',
                backgroundColor: COLORS.limeBright,
                transform: `scale(${pulseDot})`,
                display: 'inline-block',
              }}
            />
            Live Rankings
          </div>
          <div
            style={{
              padding: '5px 12px',
              borderRadius: 999,
              backgroundColor: cardBg,
              border: `1px solid ${border}`,
              fontSize: 12,
              color: textSub,
              fontWeight: 600,
            }}
          >
            Last 90 Days
          </div>
        </div>
      </div>

      {/* KPI Row */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 12 }}>
        {[
          { label: 'Organic Traffic', value: `${trafficVal}K`, delta: '+284%', Icon: Globe, color: COLORS.limePrimary },
          { label: 'Top 3 Keywords', value: `${kwVal}`, delta: '+62 new', Icon: Search, color: '#38BDF8' },
          { label: 'Domain Rating', value: `${drVal} / 100`, delta: '+19 DR', Icon: TrendingUp, color: '#FBBF24' },
          { label: 'Qualified Leads', value: `${leadsVal} / mo`, delta: '+3.4x ROI', Icon: Target, color: COLORS.emerald },
        ].map((kpi, idx) => (
          <div
            key={idx}
            style={{
              backgroundColor: cardBg,
              border: `1px solid ${border}`,
              borderRadius: 14,
              padding: 14,
              display: 'flex',
              flexDirection: 'column',
              gap: 6,
            }}
          >
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <span style={{ fontSize: 11, color: textSub, fontWeight: 600 }}>{kpi.label}</span>
              <kpi.Icon size={14} color={kpi.color} />
            </div>
            <div style={{ fontSize: 22, fontWeight: 800, letterSpacing: '-0.02em' }}>{kpi.value}</div>
            <div style={{ fontSize: 11, fontWeight: 700, color: isDark ? COLORS.limeBright : '#228B22' }}>
              {kpi.delta}
            </div>
          </div>
        ))}
      </div>

      {/* Charts Row */}
      <div style={{ display: 'grid', gridTemplateColumns: '1.7fr 1fr', gap: 14 }}>
        {/* Area Line Chart */}
        <div
          style={{
            backgroundColor: cardBg,
            border: `1px solid ${border}`,
            borderRadius: 16,
            padding: 16,
          }}
        >
          <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 12 }}>
            <span style={{ fontSize: 14, fontWeight: 700 }}>Organic Clicks Growth</span>
            <span style={{ fontSize: 12, color: isDark ? COLORS.limeBright : '#2E6B05', fontWeight: 700 }}>
              ▲ +284% YoY
            </span>
          </div>
          <svg width="100%" height="145" viewBox="0 0 400 145" style={{ overflow: 'visible' }}>
            <defs>
              <linearGradient id="trafficGrad" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stopColor={COLORS.limePrimary} stopOpacity="0.48" />
                <stop offset="100%" stopColor={COLORS.limePrimary} stopOpacity="0.0" />
              </linearGradient>
            </defs>
            {[30, 70, 110].map((y) => (
              <line key={y} x1="0" y1={y} x2="395" y2={y} stroke={border} strokeDasharray="4 4" />
            ))}
            <path d={areaPath} fill="url(#trafficGrad)" opacity={chartProgress} />
            <path
              d={linePath}
              fill="none"
              stroke={COLORS.limePrimary}
              strokeWidth="4"
              strokeLinecap="round"
              strokeDasharray="600"
              strokeDashoffset={600 * (1 - chartProgress)}
            />
            {TRAFFIC_POINTS.map((p, idx) => (
              <circle
                key={idx}
                cx={p.x}
                cy={p.y}
                r={idx === TRAFFIC_POINTS.length - 1 ? 6 * pulseDot : 5}
                fill={bg}
                stroke={COLORS.limePrimary}
                strokeWidth={3}
                opacity={chartProgress > idx / TRAFFIC_POINTS.length ? 1 : 0}
              />
            ))}
          </svg>
        </div>

        {/* Donut Chart */}
        <div
          style={{
            backgroundColor: cardBg,
            border: `1px solid ${border}`,
            borderRadius: 16,
            padding: 16,
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            justifyContent: 'space-between',
          }}
        >
          <span style={{ fontSize: 14, fontWeight: 700, alignSelf: 'flex-start' }}>Traffic Share</span>
          <div style={{ position: 'relative', width: 100, height: 100 }}>
            <svg width="100" height="100" viewBox="0 0 100 100">
              <circle
                cx="50"
                cy="50"
                r={donutRadius}
                fill="none"
                stroke={isDark ? 'rgba(255,255,255,0.1)' : 'rgba(0,0,0,0.08)'}
                strokeWidth="12"
              />
              <circle
                cx="50"
                cy="50"
                r={donutRadius}
                fill="none"
                stroke={COLORS.limePrimary}
                strokeWidth="12"
                strokeLinecap="round"
                strokeDasharray={`${organicSegment} ${donutCircumference}`}
                strokeDashoffset={donutOffset}
                transform="rotate(-90 50 50)"
              />
            </svg>
            <div
              style={{
                position: 'absolute',
                inset: 0,
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <span style={{ fontSize: 20, fontWeight: 800 }}>
                {Math.round(72 * countProgress)}%
              </span>
              <span style={{ fontSize: 10, color: textSub }}>Organic</span>
            </div>
          </div>
          <div style={{ fontSize: 11, color: textSub, fontWeight: 600 }}>Zero Ad Spend Required</div>
        </div>
      </div>
    </div>
  );
};
