#!/usr/bin/env node
// Checks the capture page's JS downsampler (SayboardKeyboard/
// WebAudioCapture.swift) against the same cases as the Swift mirror
// (Shared/InKeyboardDictation.swift BoxAverageDownsampler, tested in
// SayboardTests/InKeyboardDictationTests.swift). Extracts the inline
// <script> from the Swift source so the two can never silently drift
// in the harness itself. Run: node scripts/test-inkeyboard-js.js
'use strict';
const fs = require('fs');
const path = require('path');

const swift = fs.readFileSync(
  path.join(__dirname, '..', 'SayboardKeyboard', 'WebAudioCapture.swift'),
  'utf8',
);
const match = swift.match(/<script>([\s\S]*?)<\/script>/);
if (!match) {
  console.error('FAIL: no <script> found in WebAudioCapture.swift');
  process.exit(1);
}
const moduleShim = { exports: {} };
new Function('module', 'exports', match[1])(moduleShim, moduleShim.exports);
const { createDownsampler, encodePCM } = moduleShim.exports;

let failures = 0;
function check(name, actual, expected) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a === e) {
    console.log(`ok: ${name}`);
  } else {
    failures += 1;
    console.error(`FAIL: ${name}\n  actual   ${a}\n  expected ${e}`);
  }
}

// 48 kHz -> 16 kHz: step 3, box average of each triple.
{
  const d = createDownsampler(48000);
  check('targetRate 48k', d.targetRate, 16000);
  check(
    '48k box average',
    Array.from(d.process(new Float32Array([0.3, 0.3, 0.3, -0.6, 0, 0.6]))),
    [Math.trunc(0.3 * 32767), 0],
  );
}
// Carry across chunks: position/sum/count persist between callbacks.
{
  const d = createDownsampler(48000);
  const first = Array.from(d.process(new Float32Array([0.9, 0.9])));
  const second = Array.from(d.process(new Float32Array([0.9, 0, 0, 0])));
  check('carry first chunk empty', first, []);
  check('carry second chunk', second, [Math.trunc(0.9 * 32767), 0]);
}
// 8 kHz Bluetooth route stays 8 kHz (M3), step 1, clamped.
{
  const d = createDownsampler(8000);
  check('targetRate 8k', d.targetRate, 8000);
  check(
    '8k passthrough clamped',
    Array.from(d.process(new Float32Array([0.5, -0.5, 2, -2]))),
    [Math.trunc(0.5 * 32767), Math.trunc(-0.5 * 32767), 32767, -32767],
  );
}
// 44.1 kHz: step 2.75625, first output after 3 samples.
{
  const d = createDownsampler(44100);
  check('targetRate 44.1k', d.targetRate, 16000);
  check(
    '44.1k first outputs',
    Array.from(d.process(new Float32Array([0.6, 0.6, 0.6, 0.6, 0.6, 0.6]))).length,
    2,
  );
}
// RMS and base64 round-trip.
{
  const d = createDownsampler(16000);
  check('rms of constant', Math.round(d.rms(new Float32Array([0.5, -0.5])) * 1000), 500);
  check('rms empty', d.rms(new Float32Array([])), 0);
  const pcm = new Int16Array([1, -2, 300, -4000]);
  const decoded = Buffer.from(encodePCM(pcm), 'base64');
  check('encodePCM bytes', Array.from(decoded), Array.from(Buffer.from(pcm.buffer)));
}

if (failures > 0) {
  console.error(`${failures} failure(s)`);
  process.exit(1);
}
console.log('all in-keyboard JS checks passed');
