import Foundation
import JavaScriptCore
import Testing

@testable import IdleScreenRenderer

@Suite("Aquarium animal behavior")
struct AquariumBehaviorTests {
  /// Exercise the shipped motion code without a GPU, a web view, or a wall clock.
  private func evaluateMotion(_ test: String) throws {
    let runtime = try #require(IdleScreenAquariumRuntime.sceneURL).deletingLastPathComponent()
    let context = try #require(JSContext())
    for path in [
      "vendor/three.min.js", "surface-motion.js", "fish-motion.js", "cleaner-poses-v2.js",
      "cleaner-pane-art.js", "cleaner-scale-adapter.js",
    ] {
      let url = runtime.appendingPathComponent(path)
      context.evaluateScript(try String(contentsOf: url, encoding: .utf8), withSourceURL: url)
      try #require(
        context.exception == nil, "Loading \(path) failed: \(context.exception?.toString() ?? "")")
    }
    let result = context.evaluateScript(
      """
      (() => {
        const bounds = {halfWidth:7, bedLevel:0, waterLevel:8, frontZ:4, backZ:-4};
        const motion = AquariumSurfaceMotion;
        const check = (ok, message) => { if (!ok) throw new Error(message); };
        \(test)
        return true;
      })()
      """)
    #expect(result?.toBool() == true, "Motion check failed: \(context.exception?.toString() ?? "")")
  }

  @Test func eachGlassGrazerKeepsContactAndItsOwnCadence() throws {
    try evaluateMotion(
      """
      function trace(kind, hz) {
        const a = motion.create(THREE, new THREE.Vector3(0,3,3.96),8401,kind,'glass');
        const goal = new THREE.Vector3(4,4,3.96);
        let distance = 0, peak = 0, still = 0;
        for(let i=0; i<20*hz; i++){
          const before = a.position.clone(), old = a.facing;
          motion.step(THREE,a,1/hz,goal,bounds,null,null,[a],'approach');
          motion.settle(a,before,old,1/hz,1,'approach');
          check(Math.abs(a.position.z-3.96)<1e-8,'lost contact with front glass');
          const delta = before.distanceTo(a.position);
          if(delta<1e-7) still++;
          distance += delta; peak = Math.max(peak, delta*hz);
        }
        const before = a.position.clone(), frame = a.frame;
        for(let i=0;i<hz;i++){
          motion.step(THREE,a,1/hz,goal,bounds,null,null,[a],'graze');
          motion.settle(a,before,a.facing,1/hz,1,'graze');
        }
        check(a.position.equals(before) && a.frame>frame,'grazing should animate in place');
        return {distance,peak,still};
      }
      const oto = trace('otocinclus',20), snail = trace('snail',20);
      check(oto.still>snail.still && oto.peak>4*snail.peak,'scoots and glides should differ');
      check(oto.peak<.34 && snail.peak<.055,'unsafe surface speed');
      check(Math.abs(oto.distance-trace('otocinclus',30).distance)<.025,'frame rate changed pace');
      """)
  }

  @Test func glassSuckerBracesBeforeReversingWithoutOrbiting() throws {
    try evaluateMotion(
      """
      for(const hz of [20,30]){
        const a=motion.create(THREE,new THREE.Vector3(0,3,3.96),8402,'otocinclus','glass');
        a.glassHeading={along:1,up:0};
        const goal=new THREE.Vector3(-.12,3.01,3.96);
        let prior=0,total=0;
        for(let i=0;i<24*hz;i++){
          const before=a.position.distanceTo(goal);
          motion.step(THREE,a,1/hz,goal,bounds,null,null,[a],'approach');
          const angle=Math.atan2(a.glassHeading.up,a.glassHeading.along),d=angle-prior;
          const turn=Math.abs(Math.atan2(Math.sin(d),Math.cos(d)));
          check(turn*hz<Math.PI/4,'spun too fast');
          check(a.position.distanceTo(goal)<=before+1e-8,'scooted away during reversal');
          total+=turn;
          prior=angle;
        }
        check(total<Math.PI+.1 && a.position.distanceTo(goal)<.08,'orbited or stalled');
      }
      """)
  }

  @Test func crowdedGrazersDoNotSpinAroundASharedPatch() throws {
    try evaluateMotion(
      """
      for(const hz of [20,30]){
        const agents=Array.from({length:3},(_,j)=>motion.create(THREE,
          new THREE.Vector3(.15*(j-1),3+.02*j,3.96),8411+j*101,'otocinclus','glass'));
        const goal=new THREE.Vector3(.05,3.14,3.96);
        for(let i=0;i<12*hz;i++)for(const a of agents){
          motion.step(THREE,a,1/hz,goal,bounds,null,null,agents,'approach');
          const h=a.glassHeading;
          const angle=h.up||h.along?Math.atan2(h.up,h.along):Math.PI/2;
          const delta=angle-(a.previousAngle??Math.PI/2);
          a.previousAngle=angle;
          a.turns??=[];
          a.turns.push(Math.abs(Math.atan2(Math.sin(delta),Math.cos(delta))));
          if(a.turns.length>2*hz)a.turns.shift();
          check(a.turns.reduce((sum,x)=>sum+x,0)<Math.PI/2,'spun while competing for food');
        }
      }
      """)
  }

  @Test func suckerMouthStaysAnchoredWhileFinsMove() throws {
    try evaluateMotion(
      """
      const poses=new Set();
      for(let phase=0;phase<4;phase++){
        const pixels=new Map();
        const ctx={fillRect(x,y,w,h){
          check(w===1 && h===1 && Number.isInteger(x) && Number.isInteger(y),'off grid');
          pixels.set(y*32+x,this.fillStyle);
        }};
        const art=AquariumCleanerPaneArt.createSprite('otocinclus',phase,'daylight','natural',
          {pane:'front',createCanvas:()=>({getContext:()=>ctx})});
        const metrics=AquariumCleanerScaleAdapter.metrics(art);
        check(metrics.anchor.join() === '16.5,10.5' && pixels.has(336),'mouth slipped');
        check(new Set(pixels.values()).size<=12,'palette grew');
        poses.add(JSON.stringify(art.anatomy.parts.caudal));
      }
      check(poses.size>=3,'tail is rigid');
      """)
  }

  @Test func shrimpRejectIsolatedReversalsAndClimbWithoutSnapping() throws {
    try evaluateMotion(
      """
      const a = motion.create(THREE,new THREE.Vector3(0,.12,0),8401,'shrimp');
      const goal = new THREE.Vector3(3,.12,0);
      for(let i=0;i<100;i++){
        const before=a.position.clone(), old=a.facing;
        motion.step(THREE,a,.05,goal,bounds,null,()=>({y:.27}),[a],'approach');
        motion.settle(a,before,old,.05,.8,'approach');
        check(a.position.distanceTo(before)<=.05*a.speed*1.27,'one-frame support jump');
      }
      check(a.position.y>.26 && a.stride>0,'failed to climb');
      function nudge(dx) {
        const before=a.position.clone(), old=a.facing;
        a.position.x+=dx; a.facing=Math.sign(dx);
        motion.settle(a,before,old,.05,.8,'approach');
      }
      for(let i=0;i<20;i++) { nudge(-.004); nudge(.004); check(a.facing===1,'turn jitter'); }
      for(let i=0;i<5;i++) nudge(-.004);
      check(a.facing===-1,'sustained reversal ignored');
      """)
  }

  @Test func fishTurnAndCoastWithinTheSwimBudget() throws {
    try evaluateMotion(
      """
      const f = AquariumFishMotion.createAgent(THREE,new THREE.Vector3(0,3,0),8421);
      f.target = new THREE.Vector3(-4,4,.5);
      let maxYaw=0, minBeat=Infinity, maxBeat=0;
      for(let i=0;i<120;i++){
        const before=f.position.clone(), fin=f.fin;
        AquariumFishMotion.step(THREE,[f],.05,i*.05,bounds);
        const beat=(f.fin-fin)*20;
        maxYaw=Math.max(maxYaw,f.yaw); minBeat=Math.min(minBeat,beat); maxBeat=Math.max(maxBeat,beat);
        check(Math.abs(f.pitch)<=.29 && f.position.distanceTo(before)<=.027501,'swim limit');
      }
      check(f.facing===-1 && maxYaw>1,'fish did not bank through its turn');
      check(minBeat>0 && maxBeat>minBeat*1.5,'constant fin cadence');
      """)
  }

  @Test func behaviorIsDeterministicAndClocksFailSafely() {
    let first = IdleScreenAquariumBehavior.animals(at: 16, seed: 42)
    #expect(first == IdleScreenAquariumBehavior.animals(at: 16, seed: 42))
    #expect(first != IdleScreenAquariumBehavior.animals(at: 16, seed: 43))
    #expect(
      IdleScreenAquariumBehavior.animals(at: .nan, seed: 42)
        == IdleScreenAquariumBehavior.animals(at: 0, seed: 42))
    #expect(
      IdleScreenAquariumBehavior.animals(at: -5, seed: 42)
        == IdleScreenAquariumBehavior.animals(at: 0, seed: 42))
    #expect(IdleScreenAquariumBehavior.animals(at: .greatestFiniteMagnitude, seed: 42).count == 10)
  }

  @Test func speciesHaveDistinctActivitiesAndRealPauses() {
    let samples = (0..<400).map { IdleScreenAquariumBehavior.animals(at: Double($0) / 2, seed: 0) }
    let cherry = samples.map { $0[0] }
    #expect(cherry.contains { $0.activity == .walking })
    #expect(cherry.contains { $0.activity == .grazing })
    #expect(samples.contains { $0[8].activity == .striking })
    #expect(samples.allSatisfy { $0[9].activity == .hovering || $0[9].activity == .turning })
    for pair in zip(cherry, cherry.dropFirst())
    where pair.0.activity == .grazing && pair.1.activity == .grazing {
      #expect(pair.0.x == pair.1.x)
      #expect(pair.0.y == pair.1.y)
    }
  }

  @Test func motionAndTurnsStayContinuousAndInsideTheTank() {
    var previous = IdleScreenAquariumBehavior.animals(at: 0, seed: 77)
    for tick in 1...4_000 {
      let current = IdleScreenAquariumBehavior.animals(at: Double(tick) / 20, seed: 77)
      for (old, new) in zip(previous, current) {
        #expect(abs(old.x - new.x) < 1)
        #expect(abs(old.y - new.y) < 1)
        #expect(abs(old.horizontalScale - new.horizontalScale) < 0.2)
        #expect(new.x >= 32 && new.x <= 352)
        #expect(new.y >= 50 && new.y <= 196)
        #expect(new.scale >= 0.7 && new.scale <= 1)
        if old.facingRight != new.facingRight {
          #expect(new.horizontalScale < 0.3)
        }
      }
      previous = current
    }
  }

  @Test func swimmingChangesDepthAndPunchesRecover() {
    let samples = (0..<800).map { IdleScreenAquariumBehavior.animals(at: Double($0) / 10, seed: 0) }
    #expect(Set(samples.map { $0[9].scale }).count > 10)
    let striking = samples.map { $0[8] }.filter { $0.activity == .striking }
    #expect(striking.contains { $0.strikeProgress > 0.8 })
    #expect(striking.contains { $0.strikeProgress < 0.2 })
    for (current, later) in zip(samples, samples.dropFirst(20))
    where current[8].activity == .striking {
      #expect(later[8].activity != .striking)
    }
  }
}
