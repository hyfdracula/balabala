// 独立进程运行，所有上游响应均由内存提供，避免改写其他套件的全局设置及播放器单例。
import { test } from 'node:test'
import { pathToFileURL } from 'node:url'
import path from 'node:path'
import assert from 'node:assert/strict'

const load = name => import(pathToFileURL(path.resolve('entry/src/main/ets', name + '.ets')).href)
const { PrefsStore, defaultAppSettings } = await load('core/storage/PrefsStore')
const { HomeRcmdCache: home } = await load('core/storage/HomeRcmdCache')
const { BiliFeedApi } = await load('core/api/BiliFeedApi')
const { BiliVideoApi } = await load('core/api/BiliVideoApi')
const { NetUtil } = await load('core/net/NetUtil')
const { AvPlayerController: Controller } = await load('core/player/AvPlayerController')
const { LocalMpdServer } = await load('core/player/DashMpdBuilder')
const { PlayPreloadCache: warm } = await load('core/player/PlayPreloadCache')
const { storyNextPreloadPolicy } = await load('feature/story/StorySlideAndHelpers')
const { DiagLog } = await load('common/DiagLog')
const tick = () => new Promise(resolve => setImmediate(resolve))
const mpd = LocalMpdServer.shared()
let cfg = defaultAppSettings()
PrefsStore.settings = () => cfg
NetUtil.isCellular = () => true
NetUtil.buildOrderedCdnUrls = url => [url]
Controller.warmPool = () => {}
DiagLog.record = () => {}

// 模拟空推荐池、没有滚动或播放、条目无重复。只统计额外备货，不含当前屏幕。
let pages = 0, images = 0, faces = 0
home.currentContextKey = () => 'fixture'
home.collectActiveDedupKeys = () => new Set()
home.isUserScrolling = home.isPlayerRouteActive = home.isAnimationPriorityBusy = () => false
home.pruneOrphanCoverFilesAsync = home.persistIndexAsync = home.yieldIfAnimationBusy = async () => {}
home.nextFreshIndex = () => ++pages
home.downloadCoverToDisk = async url => {
  if (url.includes('/face')) faces++
  images++
  return true
}
BiliFeedApi.fetchRecommend = async (page, count) => ({
  items: Array.from({length: count}, (_, i) => ({
    bvid: 'BVTEST' + page + '_' + i, cid: page * 100 + i + 1, aid: page * 100 + i + 1,
    cover: 'https://example.invalid/' + page + '-' + i + '.webp',
    ownerFace: 'https://example.invalid/face' + page + '-' + i + '.webp'
  }))
})

test('首页蜂窝补两组共 40 张封面，保留省流阅读和 Wi-Fi 策略', async () => {
  for (const opt of [{}, {cellularWarn: true}, {homeLayout: 'large'}]) {
    cfg = {...defaultAppSettings(), ...opt}
    home.poolSets = []
    home.refillPageSize = opt.homeLayout === 'large' ? 30 : 20
    pages = images = faces = 0
    await home.runRefillLoop()
    assert.deepEqual(home.poolSets.map(set => set.items.length), [20, 20])
    assert.deepEqual([pages, images, faces], [2, 40, 0])
    await home.runRefillLoop()
    assert.deepEqual([pages, images], [2, 40])
  }
  cfg = {...defaultAppSettings(), dataSaverReadMode: true}
  home.poolSets = []
  pages = images = faces = 0
  await home.runRefillLoop()
  assert.deepEqual([pages, images], [0, 0])
  NetUtil.isCellular = () => false
  cfg = {...defaultAppSettings(), homeLayout: 'large'}
  await home.runRefillLoop()
  assert.deepEqual([pages, images, faces], [4, 240, 120])
  let mobile = false
  NetUtil.isCellular = () => mobile
  const before = images
  home.downloadCoverToDisk = async () => { mobile = true; images++; return true }
  await home.downloadUrlsWithLimit(['https://example.invalid/a', 'https://example.invalid/b'], home.generation, 1)
  assert.equal(images - before, 1)
})

// 内存中响应每一个真实代理代码发起的 HTTP Range。没有启动监听和真实连接。
mpd.port = 61000
mpd.warmUp = mpd.ensureStarted = async () => {}
mpd.createWriterForTarget = () => ({
  setOnWriteError() {}, abort() {}, enqueue() {}, hasError: () => false, isBackpressured: () => false, finish: async () => {}
})
let currentRange, waitForFirstBlock = null
let seq = 0, bytes = 0, api = 0, ranges = []
mpd.buildUpstreamHeaders = range => {
  currentRange = range
  ranges.push(range)
  return {range}
}
mpd.releaseMediaSession = () => {}
mpd.acquireMediaSession = () => ({session: {
  cancel() { this.cancelled = true },
  async fetch(req) {
    const [start, end] = currentRange.slice(6).split('-').map(Number)
    const size = end - start + 1
    assert.ok(size > 0 && size < 5 * 1024 * 1024)
    if (start > 0 && waitForFirstBlock) {
      const wait = waitForFirstBlock
      waitForFirstBlock = null
      await wait
      if (this.cancelled) return {statusCode: 0}
    }
    const handlers = Object.getOwnPropertyDescriptor(req, 'configuration').value.tracing.httpEventsHandler
    handlers.onStatusCodeReceive(206)
    handlers.onHeaderReceive({'Content-Range': 'bytes ' + start + '-' + end + '/20000000'})
    handlers.onDataReceive(new ArrayBuffer(size))
    bytes += size
    return {statusCode: 206}
  }
}})
const firstVideo = {80: 625000, 64: 375000, 32: 187500}
function fixture(qn, id) {
  const width = {80: 1080, 64: 720, 32: 480}[qn]
  const base = {backupUrls: [], initRange: '0-799', indexRange: '800-4095'}
  const url = 'https://example.invalid/upgcxcode/fixture-' + id
  return {
    durationMs: 60000, durlFallbackUrl: '',
    dashVideos: [{...base, id: qn, width, height: Math.round(width * 16 / 9), frameRate: '30',
      mimeType: 'video/mp4', codecs: 'avc1.640028', baseUrl: url + '-v.m4s', bandwidth: firstVideo[qn] * 4}],
    dashAudios: [{...base, id: 30232, width: 0, height: 0, frameRate: '',
      mimeType: 'audio/mp4', codecs: 'mp4a.40.2', baseUrl: url + '-a.m4s', bandwidth: 132000}]
  }
}
BiliVideoApi.fetchDetail = async () => ({cid: seq})
BiliVideoApi.fetchPlayUrl = async (_, id, qn) => { api++; return fixture(qn, id) }
async function publish(b, compact = true, seek = false) {
  await mpd.publishProxyDashSession(b, b.dashVideos, b.dashAudios[0], seek, 1, compact)
  await tick()
  return mpd.lastSessionId()
}
function reset() {
  seq++
  ranges = []
  bytes = api = 0
  return 'BVTEST' + seq
}

test('蜂窝下只预取播放信息，确认、阅读和仅 Wi-Fi 自动播放均不预取音视频', async () => {
  NetUtil.isCellular = () => true
  cfg = defaultAppSettings()
  assert.equal(storyNextPreloadPolicy(), 'address')
  for (const knownCid of [true, false]) {
    const bv = reset()
    const cid = knownCid ? seq : 0
    const entry = warm.warmVideo(bv, cid, 80, false, false, 'address')
    assert.equal(warm.warmVideo(bv, cid, 80, false, false, 'address'), entry)
    // 地址在网络切回 Wi-Fi 后才返回，也不能隐式升级到媒体预热。
    NetUtil.isCellular = () => false
    await entry.streamTask
    await tick()
    assert.equal(api, 1)
    assert.deepEqual(ranges, [])
    assert.deepEqual(entry.prewarmUrls, [])
    assert.equal(warm.take(bv, seq), entry)
    NetUtil.isCellular = () => true
  }
  warm.warmOnTouch(reset(), seq)
  await tick()
  assert.equal(api, 0)
  for (const opt of [{cellularWarn: true}, {dataSaverReadMode: true}, {autoPlayWifiOnly: true}, {}]) {
    cfg = {...defaultAppSettings(), ...opt}
    assert.equal(storyNextPreloadPolicy(), opt.cellularWarn || opt.dataSaverReadMode ? 'skip' : 'address')
    const bv = reset()
    warm.warmVideo(bv, seq)
    await warm.take(bv, seq)?.streamTask
    await tick()
    assert.deepEqual(ranges, [])
  }
  NetUtil.isCellular = () => false
  warm.prewarmBundle(fixture(80, 'wifi'), 80)
  await tick()
  assert.equal(ranges.length, 2)
  mpd.cancelOrphanPrewarmSlots()
})

test('Story 地址返回前退后台或切走时，已知和待解析 CID 及重复命中均不启动媒体预热', async () => {
  NetUtil.isCellular = () => false
  cfg = defaultAppSettings()
  for (const known of [true, false]) {
    const bv = reset()
    let canPrepare = true
    const start = () => warm.warmVideo(bv, known ? seq : 0, 80, false, true, 'media', () => canPrepare)
    const entry = start()
    assert.equal(start(), entry)
    canPrepare = false
    await entry.streamTask
    await tick()
    assert.equal(api, 1)
    assert.deepEqual(ranges, [])
    assert.equal(warm.take(bv, seq), entry)
  }
})

test('蜂窝普通播放保留原首段，续播仅取索引，Wi-Fi 竖屏仍可立即预读', async () => {
  cfg = defaultAppSettings()
  NetUtil.isCellular = () => true
  reset()
  const normal = await publish(fixture(80, seq), false)
  assert.equal(bytes, 1253374)
  mpd.cancelSession(normal)
  reset()
  const seek = await publish(fixture(80, seq), true, true)
  assert.equal(bytes, 8192)
  mpd.cancelSession(seek)
  reset()
  NetUtil.isCellular = () => false
  const wifi = await publish(fixture(80, seq))
  const session = mpd.sessions.get(wifi)
  const video = session.videoTargets[0]
  const initial = bytes
  assert.ok(initial > 1253374)
  const served = await mpd.tryServeFromHeadCache({send: async () => {}}, wifi, session, video,
    'bytes=4096-629095', () => false, () => {})
  await tick()
  assert.ok(served && bytes > initial)
  mpd.cancelSession(wifi)
  assert.equal(mpd.totalRollingBytes, 0)
})

test('竖屏快划只补首个请求的缺口，稳定播放再预读，切走取消且回滑可恢复', async () => {
  NetUtil.isCellular = () => true
  cfg = defaultAppSettings()
  const bv = reset()
  const ctrl = new Controller({onBuffering() {}, onError() {}})
  ctrl.setCompactBufferMode(true)
  await warm.warmVideo(bv, seq, 80, true, true).streamTask
  await tick()
  ctrl.abortCurrentLoad()
  const sid = await publish(await warm.take(bv, seq).streamTask)
  const session = mpd.sessions.get(sid)
  ctrl.activeDashSid = sid
  assert.equal(ranges.length, 2)
  assert.ok(bytes > 8192 && bytes <= 8192 + 336 * 1024)
  const read = async (track, n) => {
    const hit = await mpd.tryServeFromHeadCache({send: async () => {}}, sid, session, track,
      'bytes=4096-' + (4095 + n), () => false, () => {})
    assert.ok(hit)
  }
  const video = session.videoTargets[0]
  await read(video, firstVideo[80])
  await read(session.audioTarget, 66000)
  await tick()
  assert.equal(bytes, 8192 + firstVideo[80] + 80 * 1024)
  assert.equal(ranges.length, 3)
  // 接下来的硬解 Range 不能因为块对齐而多取半兆，也不能等预读窗口才返回。
  const start = 4096 + firstVideo[80]
  const end = start + 4095
  assert.equal(await mpd.tryServeViaRollingCache({send: async () => {}}, sid, session, video,
    'bytes=' + start + '-' + end, () => false, () => {}), true)
  await tick()
  assert.equal(ranges.at(-1), 'bytes=' + start + '-' + end)
  const cached = mpd.totalRollingBytes
  assert.equal(cached, 4096)
  const pump = () => mpd.pumpRollingReadAhead(sid, session, video, video.readAheadAnchor)
  const before = ranges.length
  mpd.setCompactPlaybackActive(sid, true)
  pump()
  assert.equal(ranges.length, before)
  session.playingSinceMs -= 2000
  let resume
  waitForFirstBlock = new Promise(r => { resume = r })
  pump()
  await tick()
  assert.equal(ranges.length, before + 1)
  ctrl.silenceAndPauseNow(false)
  assert.equal(video.rollingBlocks.length, 1)
  assert.equal(mpd.totalRollingBytes, cached)
  const next = await publish(fixture(80, 'next'))
  const paused = ranges.length, pausedBytes = bytes
  resume()
  await tick()
  pump()
  assert.equal(ranges.length, paused)
  assert.equal(bytes, pausedBytes)
  assert.equal(mpd.resolveActiveRollingSessionId(), next)
  mpd.cancelSession(next)
  mpd.setCompactPlaybackActive(sid, true)
  session.playingSinceMs -= 2000
  pump()
  await tick()
  assert.ok(ranges.length > paused)
  assert.equal(mpd.totalRollingBytes, cached + 512 * 1024)
  ctrl.silenceAndPauseNow(true)
  assert.equal(mpd.sessions.size, 0)
  assert.equal(mpd.totalRollingBytes, 0)
})
