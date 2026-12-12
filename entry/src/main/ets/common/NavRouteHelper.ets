import { HeroTransition } from './HeroTransition';
import { PlayerRouteParam, StoryRouteParam } from './Types';

let nextRouteTokenSeq: number = 0;

/** 为每次播放页 / Story 路由分配全局递增唯一令牌，彻底区分新入栈与子页回退 */
export function allocateRouteToken(): number {
  nextRouteTokenSeq += 1;
  return nextRouteTokenSeq;
}

/** 构造播放页路由内容签名（用于在极端系统复用场景下识别目标媒体变更） */
export function playerRouteSignature(p: PlayerRouteParam | null | undefined): string {
  if (p === null || p === undefined) {
    return '';
  }
  const bv: string = p.bvid !== undefined ? p.bvid : '';
  const aid: number = p.aid !== undefined && Number.isFinite(p.aid) ? Math.floor(p.aid) : 0;
  const cid: number = p.cid !== undefined && Number.isFinite(p.cid) ? Math.floor(p.cid) : 0;
  const live: number = p.isLive === true ? 1 : 0;
  const rid: number = p.roomId !== undefined && Number.isFinite(p.roomId) ? Math.floor(p.roomId) : 0;
  const bgm: number = p.isBangumi === true ? 1 : 0;
  const sid: number = p.seasonId !== undefined && Number.isFinite(p.seasonId) ? Math.floor(p.seasonId) : 0;
  const ep: number = p.epId !== undefined && Number.isFinite(p.epId) ? Math.floor(p.epId) : 0;
  const page: number = p.pageIndex !== undefined && Number.isFinite(p.pageIndex) ? Math.floor(p.pageIndex) : 0;
  const start: number = p.startMs !== undefined && Number.isFinite(p.startMs) ? Math.floor(p.startMs) : 0;
  const tab: string = p.initialTab !== undefined ? p.initialTab : '';
  return bv + '|' + aid + '|' + cid + '|' + live + '|' + rid + '|' + bgm + '|' + sid + '|' + ep + '|' + page + '|' + start + '|' + tab;
}

/**
 * 强制以 LaunchMode.NEW_INSTANCE 压入播放页：
 * - 若上一次退场自定义转场仍在途，先温和收敛避免新旧转场叠帧触发系统复用或丢回调；
 * - 规避鸿蒙 Navigation 在默认 STANDARD 模式下复用刚退栈/缓存的同名 'player' NavDestination，
 *   杜绝退出视频后点击下一个视频仍进入上一个视频的问题。
 */
export function pushFreshPlayerRoute(stack: NavPathStack, param: PlayerRouteParam, animated: boolean = true): void {
  if (HeroTransition.isPopInFlight()) {
    HeroTransition.flushActiveNavTransition();
  }
  param.routeToken = allocateRouteToken();
  const info: NavPathInfo = new NavPathInfo('player', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.pushPath(info, opts);
}

/** 强制以 LaunchMode.NEW_INSTANCE 压入 Story 竖屏连刷页 */
export function pushFreshStoryRoute(stack: NavPathStack, param: StoryRouteParam, animated: boolean = true): void {
  if (HeroTransition.isPopInFlight()) {
    HeroTransition.flushActiveNavTransition();
  }
  param.routeToken = allocateRouteToken();
  const info: NavPathInfo = new NavPathInfo('story', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.pushPath(info, opts);
}

/** 强制以 LaunchMode.NEW_INSTANCE 替换栈顶为 Story 竖屏连刷页 */
export function replaceFreshStoryRoute(stack: NavPathStack, param: StoryRouteParam, animated: boolean = true): void {
  param.routeToken = allocateRouteToken();
  const info: NavPathInfo = new NavPathInfo('story', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.replacePath(info, opts);
}
