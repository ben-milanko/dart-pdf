import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dart_pdf_editor_app/adaptive_memory.dart';
import 'package:dart_pdf_editor_app/devtools.dart';
import 'package:dart_pdf_editor_app/memory_probe.dart';
import 'package:dart_pdf_editor_app/memory_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const mb = 1024 * 1024;
  const gb = 1024 * mb;
  final tools = AppDevTools.instance;
  late int oldRegistryCeiling;
  late int oldLiveBudget;

  void resetAuto() {
    tools.setPageRasterCachePolicy(const PdfPageRasterCachePolicy());
    tools.updateAutoPageRasterCache(
      const PdfPageRasterCachePolicy(),
      reason: 'test reset',
    );
    tools.useAutoPageRasterCache();
  }

  setUp(() {
    oldRegistryCeiling = PdfCacheRegistry.instance.maxTotalWeight;
    oldLiveBudget = PdfLiveRasterBudget.instance.maxBytes;
    resetAuto();
  });

  tearDown(() {
    PdfCacheRegistry.instance.handleMemoryPressure();
    PdfCacheRegistry.instance.maxTotalWeight = oldRegistryCeiling;
    PdfLiveRasterBudget.instance.maxBytes = oldLiveBudget;
    resetAuto();
    tools.clearLog();
  });

  group('idle raster warm floor (#614)', () {
    // The field trace this exists for (2026-07-31, web): the live-raster floor
    // took the whole cache envelope, the page budget walked 131MB -> 0 over
    // 45s, and the run ended in `page-raster reject ... reason=disabled`. With
    // an entry limit of 0 an enabled warm declines every page forever.
    // 4 GiB reported by navigator.deviceMemory (the trace's
    // processTarget=429496730 is exactly 0.10 x 4 GiB), and an RSS high enough
    // that the envelope left after the reserve is under the 32MB live floor -
    // which is what drove the page budget to zero in the field.
    AdaptiveMemoryDecision web({required bool warming, int rssMb = 276}) =>
        computeAdaptiveMemoryDecision(
          snapshot: AppMemorySnapshot(
            physicalBytes: 4 * gb,
            processRssBytes: rssMb * mb,
          ),
          platform: PdfPerformancePlatform.web,
          reclaimableRegistryBytes: 60 * mb,
          liveRasterBytes: 0,
          warmPageRasterFloorBytes: warming
              ? pdfWarmPageRasterFloorBytes(PdfPerformancePlatform.web)
              : 0,
        );

    test('without a warm policy the squeezed budget is unchanged', () {
      // Regression guard: the floor must not move the no-warm path at all.
      final off = web(warming: false);
      expect(off.pageRasterPolicy.maxBytes, 0);
      expect(off.pageRasterPolicy.maxEntryBytes, 0);
      expect(off.liveRasterBudgetBytes, greaterThanOrEqualTo(32 * mb));
    });

    test('an active warm policy claims a floor the live budget had taken', () {
      final on = web(warming: true);
      expect(on.pageRasterPolicy.maxBytes, greaterThan(0),
          reason: 'warming asked for memory; zero makes it a no-op');
      // A letter page at DPR 2 is ~10MB. A raised total buys nothing if no
      // single page can be admitted under it.
      expect(on.pageRasterPolicy.maxEntryBytes, greaterThanOrEqualTo(10 * mb));
      expect(on.pageRasterPolicy.maxEntryBytes,
          lessThanOrEqualTo(on.pageRasterPolicy.maxBytes));
    });

    test('the floor comes out of the live budget, not out of thin air', () {
      final off = web(warming: false);
      final on = web(warming: true);
      expect(on.liveRasterBudgetBytes, lessThan(off.liveRasterBudgetBytes),
          reason: 'the page floor is carved from the live budget');
      expect(on.liveRasterBudgetBytes, greaterThanOrEqualTo(16 * mb),
          reason: 'never below the warm-mode live floor');
      // The two together must still fit the envelope the no-warm decision
      // computed from the same snapshot, so the safe process target holds.
      expect(
        on.liveRasterBudgetBytes + on.pageRasterPolicy.maxBytes,
        lessThanOrEqualTo(
            off.liveRasterBudgetBytes + off.pageRasterPolicy.maxBytes + 1),
      );
    });

    test('a genuinely collapsed envelope still yields to zero', () {
      // Real pressure wins: the floor is a claim on the envelope, not a
      // licence to overcommit the process target.
      final crushed = web(warming: true, rssMb: 4000);
      expect(crushed.pageRasterPolicy.maxBytes, 0);
      expect(crushed.pageRasterPolicy.maxEntryBytes, 0);
    });

    test('desktop keeps a larger floor than web', () {
      expect(
        pdfWarmPageRasterFloorBytes(PdfPerformancePlatform.desktop),
        greaterThan(pdfWarmPageRasterFloorBytes(PdfPerformancePlatform.web)),
      );
      expect(
        pdfWarmPageRasterFloorBytes(PdfPerformancePlatform.web),
        greaterThan(pdfWarmPageRasterFloorBytes(PdfPerformancePlatform.mobile)),
      );
    });
  });

  test('larger desktop machines receive larger bounded raster budgets', () {
    AdaptiveMemoryDecision desktop(int ramGb) => computeAdaptiveMemoryDecision(
          snapshot: AppMemorySnapshot(
            physicalBytes: ramGb * gb,
            availableBytes: (ramGb * .7 * gb).round(),
            processRssBytes: 400 * mb,
          ),
          platform: PdfPerformancePlatform.desktop,
          reclaimableRegistryBytes: 0,
          liveRasterBytes: 0,
        );

    final small = desktop(8);
    final large = desktop(64);
    expect(large.pageRasterPolicy.maxBytes,
        greaterThan(small.pageRasterPolicy.maxBytes));
    expect(large.pageRasterPolicy.maxBytes, 5 * gb,
        reason: 'a high-headroom workstation may use the configured hard cap');
    expect(small.pageRasterPolicy.maxBytes, lessThan(1 * gb));
    expect(large.pageRasterPolicy.maxEntryBytes, lessThanOrEqualTo(256 * mb));
  });

  test('falling available memory shrinks the decision immediately', () {
    AdaptiveMemoryDecision decide(int availableMb) =>
        computeAdaptiveMemoryDecision(
          snapshot: AppMemorySnapshot(
            physicalBytes: 16 * gb,
            availableBytes: availableMb * mb,
            processRssBytes: 900 * mb,
          ),
          platform: PdfPerformancePlatform.desktop,
          reclaimableRegistryBytes: 200 * mb,
          liveRasterBytes: 100 * mb,
        );

    final roomy = decide(8000);
    final tight = decide(500);
    expect(tight.safeProcessLimitBytes, lessThan(roomy.safeProcessLimitBytes));
    expect(tight.pageRasterPolicy.maxBytes,
        lessThan(roomy.pageRasterPolicy.maxBytes));
    expect(tight.reason, 'available-memory headroom');
  });

  test('mobile process limits cap exact rasters independently of device RAM',
      () {
    final decision = computeAdaptiveMemoryDecision(
      snapshot: const AppMemorySnapshot(
        physicalBytes: 16 * gb,
        availableBytes: 8 * gb,
        processRssBytes: 180 * mb,
        processLimitBytes: 768 * mb,
      ),
      platform: PdfPerformancePlatform.mobile,
      reclaimableRegistryBytes: 0,
      liveRasterBytes: 0,
    );

    expect(decision.safeProcessLimitBytes, lessThanOrEqualTo(768 * mb));
    expect(decision.pageRasterPolicy.maxBytes, lessThanOrEqualTo(256 * mb));
  });

  test('web page admission keeps a normal high-DPI fit raster cacheable', () {
    // Field trace 2026-08-22: the total budget still had 110 MB available,
    // but `pageBytes ~/ 8` priced each entry at 14.47 MB and rejected every
    // 16.52 MB fit raster. A non-empty cache budget that admits zero pages is
    // not useful headroom.
    final decision = computeAdaptiveMemoryDecision(
      snapshot: const AppMemorySnapshot(
        physicalBytes: 4 * gb,
        processRssBytes: 120 * mb,
      ),
      platform: PdfPerformancePlatform.web,
      reclaimableRegistryBytes: 0,
      liveRasterBytes: 0,
    );

    expect(decision.pageRasterPolicy.maxBytes, greaterThan(64 * mb));
    expect(
        decision.pageRasterPolicy.maxEntryBytes, greaterThanOrEqualTo(16 * mb));
    expect(decision.pageRasterPolicy.maxEntryBytes,
        greaterThanOrEqualTo(16515776));
  });

  test('web transient heap spike needs confirmation before disabling pages',
      () {
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.web,
    );
    const roomy = AppMemorySnapshot(
      physicalBytes: 4 * gb,
      processRssBytes: 120 * mb,
    );
    const transferSpike = AppMemorySnapshot(
      physicalBytes: 4 * gb,
      processRssBytes: 300 * mb,
    );

    controller.applySnapshot(roomy);
    final before = tools.pageRasterCachePolicy.value;
    expect(before.maxBytes, greaterThan(0));

    controller.applySnapshot(transferSpike);
    expect(tools.pageRasterCachePolicy.value, before,
        reason: 'one pre-GC worker-transfer sample is not sustained pressure');
    expect(PdfCacheRegistry.instance.maxTotalWeight, 64 * mb,
        reason: 'the process-wide safety ceiling still shrinks immediately');

    controller.applySnapshot(transferSpike);
    expect(tools.pageRasterCachePolicy.value.maxBytes, 0,
        reason: 'a second tight sample confirms the lower admission policy');
  });

  // Gives the process-wide registry real occupancy, so a pressure event is
  // judged against caches that are actually holding something. Without this the
  // registry is empty and the controller (rightly) declines to punish it.
  PdfBudgetedCache<int, int> heavyCache(int bytes) {
    final cache = PdfBudgetedCache<int, int>(
      weigher: (entry) => entry,
      maxWeight: bytes * 8,
      clearsUnderMemoryPressure: true, // what enrolls it in the registry
      debugLabel: 'test-heavy',
    );
    cache.put(0, bytes);
    addTearDown(cache.dispose);
    return cache;
  }

  test('turning the warm on re-prices the page budget through the controller',
      () {
    // End to end through applySnapshot: the controller has to read the live
    // warm policy, not a value captured at construction, or flipping the
    // Developer-tools selector changes nothing until the budget happens to
    // move on its own.
    var now = DateTime(2026, 7, 31, 20, 9);
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.web,
      clock: () => now,
    );
    addTearDown(() => tools
        .setPageRasterWarmPolicy(const PdfPageRasterWarmPolicy.disabled()));
    // The field snapshot. The controller reads the *live* registry rather than
    // taking reclaimable bytes as an argument, so the caches have to actually
    // hold something for the envelope to come out where it did in the field -
    // otherwise every retained byte reads as non-cache RSS.
    heavyCache(60 * mb);
    const squeezed = AppMemorySnapshot(
      physicalBytes: 4 * gb,
      processRssBytes: 276 * mb,
    );

    tools.setPageRasterWarmPolicy(const PdfPageRasterWarmPolicy.disabled());
    controller.applySnapshot(squeezed);
    expect(tools.pageRasterCachePolicy.value.maxBytes, 0);

    tools.setPageRasterWarmPolicy(const PdfPageRasterWarmPolicy.document());
    now = now.add(const Duration(seconds: 1));
    controller.applySnapshot(squeezed);
    expect(tools.pageRasterCachePolicy.value.maxBytes, greaterThan(0),
        reason: 'the warm floor has to reach the mounted viewer');
    expect(tools.pageRasterCachePolicy.value.maxEntryBytes,
        greaterThanOrEqualTo(10 * mb),
        reason: 'and admit a page-sized raster, not just raise the total');
  });

  test('pressure halves Auto immediately and rate-limits regrowth', () {
    var now = DateTime(2026, 7, 27, 12);
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
    );
    const roomy = AppMemorySnapshot(
      physicalBytes: 64 * gb,
      availableBytes: 40 * gb,
      processRssBytes: 400 * mb,
    );
    // The caches hold half the process here, so cutting them is a real
    // mitigation and the halving below is the right response.
    heavyCache(200 * mb);

    controller.applySnapshot(roomy);
    final before = tools.pageRasterCachePolicy.value.maxBytes;
    expect(before, 5 * gb);

    controller.didHaveMemoryPressure();
    final pressured = tools.pageRasterCachePolicy.value.maxBytes;
    expect(pressured, lessThanOrEqualTo(before ~/ 2));
    expect(tools.pageRasterCacheReason, contains('memory pressure'));

    now = now.add(const Duration(minutes: 1));
    controller.applySnapshot(roomy);
    expect(tools.pageRasterCachePolicy.value.maxBytes, pressured,
        reason: 'growth stays frozen during the pressure cooldown');

    now = now.add(const Duration(minutes: 5));
    controller.applySnapshot(roomy);
    final regrown = tools.pageRasterCachePolicy.value.maxBytes;
    expect(regrown, greaterThan(pressured));
    final growthLimit = pressured + 64 * mb > (pressured * 1.25).round()
        ? pressured + 64 * mb
        : (pressured * 1.25).round();
    expect(
      regrown,
      lessThanOrEqualTo(growthLimit),
      reason: 'one sample cannot jump straight back to 5 GB',
    );
  });

  test('pressure spares the caches when they are not where the memory is', () {
    var now = DateTime(2026, 7, 27, 12);
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
    );
    // 8MB of registered cache in a 1350MB process - the 2026-07-29 trace's
    // proportions. Halving the ceiling there reclaims essentially nothing and
    // costs every retained raster, so the pages re-rasterize, RSS climbs, the
    // next sample halves it again. The memory is in live rasters and worker
    // buffers, and those have their own budget.
    heavyCache(8 * mb);
    const tight = AppMemorySnapshot(
      physicalBytes: 16 * gb,
      availableBytes: 2 * gb,
      processRssBytes: 1350 * mb,
    );

    controller.applySnapshot(tight);
    final budgetBefore = tools.pageRasterCachePolicy.value.maxBytes;
    final ceilingBefore = PdfCacheRegistry.instance.maxTotalWeight;
    final liveBefore = PdfLiveRasterBudget.instance.maxBytes;

    controller.didHaveMemoryPressure();

    expect(tools.pageRasterCachePolicy.value.maxBytes, budgetBefore,
        reason: 'a cache holding 0.5% of RSS is not the thing to cut');
    expect(PdfLiveRasterBudget.instance.maxBytes, lessThan(liveBefore),
        reason: 'the live rasters ARE the large reconstructible allocation');
    expect(tools.pageRasterCacheReason, contains('ceiling held'));

    // ...and the cooldown must not then freeze the budget at a starved value:
    // with nothing cut, the next sample is free to track the machine again.
    now = now.add(const Duration(minutes: 1));
    controller.applySnapshot(tight);
    expect(PdfCacheRegistry.instance.maxTotalWeight,
        greaterThanOrEqualTo(ceilingBefore ~/ 2),
        reason: 'no lasting pressure cap was installed');
  });

  test('a flickering low-memory flag does not ratchet the budgets down',
      () async {
    // The Windows field shape: the platform flag was `dwMemoryLoad >= 90`, and
    // a desktop with a browser open hovers there, so the flag flipped every
    // few samples. Each re-entry used to halve the page budget again and
    // restart the five-minute cooldown, walking it to its floor for good.
    var now = DateTime(2026, 9, 23, 9);
    var low = false;
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
      probe: () async => AppMemorySnapshot(
        physicalBytes: 16 * gb,
        availableBytes: 6 * gb,
        processRssBytes: 400 * mb,
        lowMemory: low,
      ),
    );
    final cache = heavyCache(200 * mb);
    await controller.start(periodic: false);
    addTearDown(controller.dispose);
    final before = tools.pageRasterCachePolicy.value.maxBytes;
    final firstPressure = now.add(const Duration(seconds: 15));

    low = true;
    now = firstPressure;
    await controller.sample();
    final pressured = tools.pageRasterCachePolicy.value.maxBytes;
    expect(pressured, lessThanOrEqualTo(before ~/ 2));

    for (var cycle = 0; cycle < 5; cycle++) {
      cache.put(0, 200 * mb); // the caches refill between flips
      low = false;
      now = now.add(const Duration(seconds: 15));
      await controller.sample();
      now = now.add(const Duration(seconds: 15));
      await controller.sample();
      low = true;
      now = now.add(const Duration(seconds: 15));
      await controller.sample();
    }
    expect(tools.pageRasterCachePolicy.value.maxBytes, pressured,
        reason: 'a repeat inside the cooldown finds the budget already halved');
    expect(tools.log.map((entry) => entry.message),
        contains(contains('again within the cooldown; budgets held')));

    // The cooldown ran from the first signal, not the last flicker.
    low = false;
    now = firstPressure.add(const Duration(minutes: 5, seconds: 1));
    await controller.sample();
    await controller.sample();
    expect(tools.pageRasterCachePolicy.value.maxBytes, greaterThan(pressured));
  });

  test('one clear sample does not end a low-memory state', () async {
    var now = DateTime(2026, 9, 23, 9);
    var low = true;
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
      probe: () async => AppMemorySnapshot(
        physicalBytes: 16 * gb,
        availableBytes: 6 * gb,
        processRssBytes: 400 * mb,
        lowMemory: low,
      ),
    );
    heavyCache(200 * mb);
    await controller.start(periodic: false);
    addTearDown(controller.dispose);
    final halvedLive = PdfLiveRasterBudget.instance.maxBytes;

    low = false;
    now = now.add(const Duration(seconds: 15));
    await controller.sample();
    expect(PdfLiveRasterBudget.instance.maxBytes, halvedLive,
        reason: 'still inside the hysteresis window');

    now = now.add(const Duration(seconds: 15));
    await controller.sample();
    expect(PdfLiveRasterBudget.instance.maxBytes, greaterThan(halvedLive),
        reason: 'the second clear sample re-derives the budgets');
  });

  test('an OS pressure callback inside the cooldown reclaims but holds budgets',
      () {
    var now = DateTime(2026, 9, 23, 9);
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
    );
    final cache = heavyCache(200 * mb);
    controller.applySnapshot(const AppMemorySnapshot(
      physicalBytes: 64 * gb,
      availableBytes: 40 * gb,
      processRssBytes: 400 * mb,
    ));
    controller.didHaveMemoryPressure();
    final pressured = tools.pageRasterCachePolicy.value.maxBytes;
    final live = PdfLiveRasterBudget.instance.maxBytes;

    cache.put(0, 200 * mb);
    now = now.add(const Duration(minutes: 1));
    controller.didHaveMemoryPressure();

    expect(cache.length, 0, reason: 'a discrete OS signal still reclaims');
    expect(tools.pageRasterCachePolicy.value.maxBytes, pressured);
    expect(PdfLiveRasterBudget.instance.maxBytes, live);
  });

  test('a hidden app does not shrink for other apps\' memory use', () async {
    var now = DateTime(2026, 9, 23, 9);
    var available = 12 * gb;
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
      probe: () async => AppMemorySnapshot(
        physicalBytes: 16 * gb,
        availableBytes: available,
        processRssBytes: 400 * mb,
      ),
    );
    heavyCache(200 * mb);
    await controller.start(periodic: false);
    addTearDown(controller.dispose);
    final before = tools.pageRasterCachePolicy.value.maxBytes;
    final ceilingBefore = PdfCacheRegistry.instance.maxTotalWeight;

    controller.didChangeAppLifecycleState(AppLifecycleState.hidden);
    available = 1 * gb; // the user opened something heavy in another app
    now = now.add(const Duration(seconds: 15));
    await controller.sample();
    expect(tools.pageRasterCachePolicy.value.maxBytes, before);
    expect(PdfCacheRegistry.instance.maxTotalWeight, ceilingBefore);

    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(tools.pageRasterCachePolicy.value.maxBytes, lessThan(before),
        reason: 'back in the foreground the machine is tracked again');
  });

  test('a fixed page override still obeys the process safety ceiling', () {
    tools.setPageRasterCachePolicy(const PdfPageRasterCachePolicy(
      maxBytes: 5 * gb,
      maxEntryBytes: 1 * gb,
    ));
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
    );

    controller.applySnapshot(const AppMemorySnapshot(
      physicalBytes: 8 * gb,
      availableBytes: 2 * gb,
      processRssBytes: 700 * mb,
    ));

    expect(tools.pageRasterCachePolicy.value.maxBytes, 5 * gb,
        reason: 'the explicit diagnostic setting remains visible');
    expect(PdfCacheRegistry.instance.maxTotalWeight, lessThan(1 * gb),
        reason: 'actual combined cache occupancy keeps the machine-safe cap');
  });

  test('mobile backgrounding clears only visited-page raster caches', () {
    final pageCache = PdfBudgetedCache<int, int>(
      weigher: (value) => value,
      maxWeight: 1000,
      clearsUnderMemoryPressure: true,
      debugLabel: 'page-full-raster',
    );
    final otherCache = PdfBudgetedCache<int, int>(
      weigher: (value) => value,
      maxWeight: 1000,
      clearsUnderMemoryPressure: true,
      debugLabel: 'other-test-cache',
    );
    addTearDown(pageCache.dispose);
    addTearDown(otherCache.dispose);
    pageCache.put(0, 100);
    otherCache.put(0, 100);
    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.mobile,
    );

    controller.didChangeAppLifecycleState(AppLifecycleState.hidden);

    expect(pageCache.length, 0);
    expect(otherCache.length, 1);
  });

  test('desktop backgrounding keeps caches briefly then trims after idle delay',
      () async {
    var now = DateTime(2026, 12, 6, 9, 45);
    final pageCache = PdfBudgetedCache<int, int>(
      weigher: (value) => value,
      maxWeight: 500 * mb,
      clearsUnderMemoryPressure: true,
      debugLabel: 'page-full-raster',
    );
    final otherCache = PdfBudgetedCache<int, int>(
      weigher: (value) => value,
      maxWeight: 500 * mb,
      clearsUnderMemoryPressure: true,
      debugLabel: 'other-test-cache',
    );
    final listener = _CountingPressureListener();
    PdfCacheRegistry.instance.addPressureListener(listener);
    addTearDown(() {
      PdfCacheRegistry.instance.removePressureListener(listener);
      pageCache.dispose();
      otherCache.dispose();
    });
    pageCache.put(0, 120 * mb);
    otherCache.put(0, 10 * mb);

    final controller = AdaptiveMemoryBudgetController(
      platform: PdfPerformancePlatform.desktop,
      clock: () => now,
      desktopBackgroundTrimDelay: const Duration(minutes: 5),
      probe: () async => const AppMemorySnapshot(
        physicalBytes: 16 * gb,
        availableBytes: 8 * gb,
        processRssBytes: 400 * mb,
      ),
    );
    await controller.start(periodic: false);
    addTearDown(controller.dispose);
    final budgetBefore = tools.pageRasterCachePolicy.value.maxBytes;
    final ceilingBefore = PdfCacheRegistry.instance.maxTotalWeight;

    controller.didChangeAppLifecycleState(AppLifecycleState.hidden);

    // Quick app switches keep the visited-page cache intact.
    now = now.add(const Duration(minutes: 2));
    await controller.sample();
    expect(pageCache.length, 1);
    expect(listener.trims, 0);

    // Once idle in the background past the delay, reconstructible rasters and
    // render workers trim without lowering the budget ceilings.
    now = now.add(const Duration(minutes: 3));
    await controller.sample();
    expect(pageCache.length, 0);
    expect(otherCache.length, 1);
    expect(listener.trims, 1);
    expect(tools.pageRasterCachePolicy.value.maxBytes, budgetBefore);
    expect(PdfCacheRegistry.instance.maxTotalWeight, ceilingBefore);

    // Subsequent background samples do not trim repeatedly.
    pageCache.put(1, 50 * mb);
    now = now.add(const Duration(minutes: 1));
    await controller.sample();
    expect(pageCache.length, 1);
    expect(listener.trims, 1);

    // Resuming resets the guard so a later idle background session trims again.
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    controller.didChangeAppLifecycleState(AppLifecycleState.hidden);
    now = now.add(const Duration(minutes: 5));
    await controller.sample();
    expect(pageCache.length, 0);
    expect(listener.trims, 2);
  });

  test('memory probe prefers platform-reported process footprint over RSS',
      () async {
    const channel = MethodChannel('dev.milanko.dartpdf/memory');
    const footprint = 512 * mb;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'snapshot') return null;
      return <String, Object?>{
        'physicalBytes': 16 * gb,
        'availableBytes': 4 * gb,
        'processRssBytes': footprint,
        'lowMemory': true,
      };
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final snapshot = await readAppMemorySnapshot();
    expect(snapshot, isNotNull);
    expect(snapshot!.physicalBytes, 16 * gb);
    expect(snapshot.availableBytes, 4 * gb);
    expect(snapshot.processRssBytes, footprint);
    expect(snapshot.lowMemory, isTrue);
  });
}

class _CountingPressureListener implements PdfMemoryPressureListener {
  int trims = 0;

  @override
  void trimMemory() => trims++;
}
