// Property-based tests for the aquarium tank checkpoint codec. The runtime file
// is plain JS that also ships inside the WKWebView, so it is loaded by path.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import fc from 'fast-check';

const require = createRequire(import.meta.url);
const runtime = '../../Sources/IdleScreenRenderer/Resources/AquariumRuntime/';
const load = name => require(runtime + name);
const ecologyModule = load('ecology.js');
const breedingModule = load('breeding.js');
const waterModule = load('water-ecosystem-v1.js');
const checkpoints = load('runtime-checkpoint.js');
const configuration = load('tank-configuration.js');

const codec = load('tank-envelope.js').createCodec({
  checkpointCodec: load('ecosystem-checkpoint.js').create({
    ecology: ecologyModule, breeding: breedingModule, water: waterModule,
  }),
  catalog: load('designer-model.js').catalog.map(({ id, placement }) => ({ id, placement })),
});

const fishChoices = configuration.choices.assets.fish;
const animals = [
  { id: 'fish-1', kind: 'fish', species: 'chili', variant: 'chili' },
  { id: 'shrimp-1', kind: 'shrimp', species: 'cherry', variant: 'red' },
  { id: 'snail-1', kind: 'snail', species: 'nerite', variant: null },
];

function baseTank() {
  const ecology = ecologyModule.create({ seed: 8401 });
  for (const a of animals) {
    Object.assign(ecology.addAnimal({ id: a.id, kind: a.kind, species: a.species, position: { x: 0, y: 1, z: 0 } }),
      { variant: a.variant, sex: 'female', maturity: 1 });
  }
  const state = {
    sceneStyle: 'basic', current: { output: 0.5 }, rasterHeight: 648, surface: { mode: 'calm' },
    room: { finish: 'neutral' }, condition: { level: 0.5, mode: 'auto' },
    assets: { gravel: 'basalt', rock: 'slate', shrimp: 'red', fish: 'chili', decor: 'none', wood: 'none', plants: 'classic', cleaners: 'classic' },
    lighting: { banks: 3, output: 1, depthSpread: 'natural', roomMode: 'auto', roomLevel: 0.5 }, preset: 'daylight',
    physical: { tankCm: { width: 60, depth: 36, height: 36, glass: 0.6, bed: 5, water: 34.5 } }, presetObjects: [],
  };
  return codec.capture({
    id: 'tank-1', name: 'Tank', state,
    live: {
      ecology, breeding: breedingModule.create({ seed: 8401, maxAnimals: 80 }),
      water: waterModule.create({ volumeL: 50, filterMaturity: 0.8 }), accountedDissolved: 0,
    },
  });
}

const tank = baseTank();
const num = (min, max) => fc.double({ min, max, noNaN: true, noDefaultInfinity: true });
const vec = n => fc.array(num(-100, 100), { minLength: n, maxLength: n });
const unitQuaternion = vec(4).filter(v => Math.hypot(...v) > 1e-3).map(v => {
  const length = Math.hypot(...v);
  return v.map(x => x / length);
});

const actorFor = animal => fc.record({
  id: fc.constant(animal.id), kind: fc.constant(animal.kind), phase: num(0, 1e6),
  facing: fc.constantFrom(-1, 1),
  fishChoice: fc.constantFrom(...fishChoices),
  color: fc.constant(animal.kind === 'shrimp' ? animal.variant : null),
  stage: fc.constantFrom('adult', 'female', 'juvenile', 'fry', 'berried', 'gravid', 'egg-carrying'),
  growthAgeDays: fc.option(num(0, 1e4), { nil: null }),
  position: vec(3), quaternion: unitQuaternion, visible: fc.boolean(), seenMolt: fc.nat(1000), moltStarted: fc.constant(null), corpseId: fc.constant(null),
  surface: animal.kind === 'fish' ? fc.constant(null) : fc.record({
    kind: fc.constant(animal.kind), surface: fc.constant('floor'), pane: fc.constant(null), position: vec(3), facing: fc.constantFrom(-1, 1),
  }),
}).map(actor => (animal.kind === 'fish' ? { ...actor, fishChoice: animal.variant } : actor));

const runtimeState = fc.record({
  clock: fc.oneof(num(0, 1e6), num(0, 1e11)),
  ecologyRate: fc.constantFrom(1, 120, 3600),
  conditionLevel: num(0, 1), conditionStart: num(0, 1),
  automaticFeedCount: fc.nat(1e6), manualFeedCount: fc.nat(1e6),
  nextFeedDue: num(0, 1e12), cut: fc.double({ min: 0, max: 1, noNaN: true }), feedCut: fc.double({ min: 0, max: 1, noNaN: true }),
  actors: fc.tuple(...animals.map(actorFor)),
}).chain(r => fc.constantFrom('automatic', 'manual').map(reason => runtimeFrom(r, reason)));

// feedStarted must stay <= clock; the interpolation can overshoot by a rounding
// step (clock 0.2, feedCut 1 gives 0.20000000000000284), so clamp it.
function runtimeFrom(r, reason) {
  const feedSequence = r.automaticFeedCount + r.manualFeedCount;
  return {
    clock: r.clock, ecologyRate: r.ecologyRate, conditionLevel: r.conditionLevel,
    conditionEpoch: Math.min(r.clock, r.clock * r.cut), conditionStart: r.conditionStart,
    feedStarted: Math.min(r.clock, -100 + (r.clock + 100) * r.feedCut), feedSequence,
    automaticFeedCount: r.automaticFeedCount, manualFeedCount: r.manualFeedCount,
    lastFeedReason: feedSequence ? reason : null, nextFeedDue: r.nextFeedDue,
    actors: r.actors, food: [],
  };
}

const checkpoint = runtimeState.map(r => ({ schemaVersion: 1, tank, runtime: r }));
const runs = { numRuns: 200, seed: 20260807 };

// Errors the codec and the layers under it throw on purpose. Anything else
// (a stray TypeError from a property access, a RangeError, a hang) is a bug.
function isControlled(error) {
  if (!(error instanceof Error)) return false;
  return error.message.startsWith('Tank checkpoint: ') || ['TankDocumentError', 'EcosystemCheckpointError'].includes(error.name) ||
    /^(Tank envelope|Full tank|Tank setup|Tank checkpoint)/.test(error.message);
}

function outcome(action) {
  try { return { value: action() }; } catch (error) { return { error }; }
}

test('a valid checkpoint normalizes, and normalizing again changes nothing', () => {
  fc.assert(fc.property(checkpoint, input => {
    const once = checkpoints.normalize(input, codec);
    assert.deepEqual(checkpoints.normalize(once, codec), once);
    assert.equal(JSON.stringify(checkpoints.normalize(once, codec)), JSON.stringify(once));
  }), runs);
});

test('a valid checkpoint survives export to JSON text and import', () => {
  fc.assert(fc.property(checkpoint, input => {
    const once = checkpoints.normalize(input, codec);
    const text = JSON.stringify(once);
    assert.deepEqual(checkpoints.importJSON(text, codec), once);
    assert.equal(JSON.stringify(checkpoints.importJSON(text, codec)), text);
  }), runs);
});

test('feedStarted at the clock boundary stays valid (clock 0.2, feedCut 1)', () => {
  const [sample] = fc.sample(checkpoint, { seed: runs.seed, numRuns: 1 });
  const runtime = runtimeFrom({ ...sample.runtime, clock: 0.2, cut: 1, feedCut: 1 }, 'manual');
  assert.equal(runtime.feedStarted, 0.2);
  const input = { ...sample, runtime };
  const once = checkpoints.normalize(input, codec);
  assert.deepEqual(checkpoints.normalize(once, codec), once);
});

test('arbitrary JSON values are accepted or rejected with the codec\'s own error', () => {
  fc.assert(fc.property(fc.jsonValue(), value => {
    const result = outcome(() => checkpoints.normalize(value, codec));
    if (result.error) assert.ok(isControlled(result.error), `uncontrolled ${result.error.name}: ${result.error.message}`);
  }), runs);
});

test('corrupting one runtime field is accepted or rejected with the codec\'s own error', () => {
  const fields = ['clock', 'ecologyRate', 'conditionLevel', 'conditionEpoch', 'conditionStart', 'feedStarted', 'feedSequence',
    'automaticFeedCount', 'manualFeedCount', 'lastFeedReason', 'nextFeedDue', 'actors', 'food'];
  fc.assert(fc.property(checkpoint, fc.constantFrom(...fields), fc.oneof(fc.jsonValue(), fc.constant(undefined), fc.constant(Number.NaN), fc.constant(Infinity)), (input, field, garbage) => {
    const corrupted = { ...input, runtime: { ...input.runtime, [field]: garbage } };
    const result = outcome(() => checkpoints.normalize(corrupted, codec));
    if (result.error) assert.ok(isControlled(result.error), `uncontrolled ${result.error.name}: ${result.error.message}`);
  }), runs);
});

test('corrupting one actor field is accepted or rejected with the codec\'s own error', () => {
  fc.assert(fc.property(checkpoint, fc.nat(animals.length - 1), fc.constantFrom('kind', 'phase', 'facing', 'fishChoice', 'color', 'stage', 'growthAgeDays', 'position', 'quaternion', 'visible', 'seenMolt', 'moltStarted', 'corpseId', 'surface'), fc.jsonValue(), (input, index, field, garbage) => {
    const actors = input.runtime.actors.map((a, i) => (i === index ? { ...a, [field]: garbage } : a));
    const result = outcome(() => checkpoints.normalize({ ...input, runtime: { ...input.runtime, actors } }, codec));
    if (result.error) assert.ok(isControlled(result.error), `uncontrolled ${result.error.name}: ${result.error.message}`);
  }), runs);
});

test('importJSON on arbitrary text parses cleanly or fails with a parse or codec error', () => {
  fc.assert(fc.property(fc.string(), text => {
    const result = outcome(() => checkpoints.importJSON(text, codec));
    if (result.error) assert.ok(result.error instanceof SyntaxError || isControlled(result.error), `uncontrolled ${result.error.name}: ${result.error.message}`);
  }), runs);
});
