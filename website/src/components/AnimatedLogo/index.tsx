import React, {useId, useState, type CSSProperties} from 'react';
import {FESTIVE, FESTIVE_COLORS} from '@site/src/festive';
import {WORDMARK_PATHS, WORDMARK_STROKE, WORDMARK_VIEWBOX} from './geometry';
import styles from './styles.module.css';

// One pen stroke writes the wordmark: the F's crossbar keeps flowing into "lux".
const WRITE_MS = 2400;
const TOTAL = WORDMARK_PATHS.reduce((sum, p) => sum + p.length, 0);

export default function AnimatedLogo(): React.JSX.Element {
  const [run, setRun] = useState(0);
  const gradientId = `flux-logo-${useId().replace(/:/g, '')}`;
  const paint = FESTIVE ? FESTIVE_COLORS.red : `url(#${gradientId})`;

  let offset = 0;
  const strokes = WORDMARK_PATHS.map((p, i) => {
    const style = {
      '--len': p.length,
      '--delay': `${(offset / TOTAL) * WRITE_MS}ms`,
      '--duration': `${(p.length / TOTAL) * WRITE_MS}ms`,
    } as CSSProperties;
    offset += p.length;
    return <path key={i} d={p.d} className={styles.stroke} style={style} />;
  });

  return (
    <div
      className={styles.logoContainer}
      onClick={() => setRun((n) => n + 1)}
      title="Flux"
      role="img"
      aria-label="Flux">
      <svg key={run} className={styles.mark} viewBox={WORDMARK_VIEWBOX} aria-hidden="true">
        <defs>
          <linearGradient id={gradientId} gradientUnits="userSpaceOnUse" x1="57" y1="37" x2="415" y2="217">
            <stop offset="0" className={styles.stopFrom} />
            <stop offset="1" className={styles.stopTo} />
          </linearGradient>
        </defs>
        <g
          fill="none"
          stroke={paint}
          strokeWidth={WORDMARK_STROKE}
          strokeLinecap="round"
          strokeLinejoin="round">
          {strokes}
        </g>
        {FESTIVE && (
          <g
            className={styles.candy}
            fill="none"
            stroke="#ffffff"
            strokeWidth={WORDMARK_STROKE * 0.86}
            strokeDasharray="9 13"
            strokeLinejoin="round"
            style={{'--write': `${WRITE_MS}ms`} as CSSProperties}>
            {WORDMARK_PATHS.map((p, i) => (
              <path key={i} d={p.d} />
            ))}
          </g>
        )}
      </svg>
    </div>
  );
}
