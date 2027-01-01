// 侧栏按一个版本化字符串保存，排序、可见性和文字选项随同一份设置一起恢复。
export const STORY_RAIL_DEFAULT: string =
  '1|custom|auto|closed|like.pin.count,comment.pin.count,coin.fold.count,fav.fold.count,share.pin.name,detail.pin.name';

export interface StoryRailButton {
  id: string;
  placement: string;
  caption: string;
}

export interface StoryRailLayout {
  custom: boolean;
  side: string;
  defaultExpanded: boolean;
  buttons: StoryRailButton[];
}

export interface StoryRailPlan {
  ids: string[];
  toggle: boolean;
  slots: number;
  labels: number;
  countLabels: number;
}

export const STORY_RAIL_IDS: string[] = ['like', 'comment', 'coin', 'fav', 'share', 'detail'];

export function storyRailName(id: string): string {
  if (id === 'like') { return '点赞'; }
  if (id === 'comment') { return '评论'; }
  if (id === 'coin') { return '投币'; }
  if (id === 'fav') { return '收藏'; }
  if (id === 'share') { return '分享'; }
  if (id === 'detail') { return '详情'; }
  return '';
}

export function storyRailHasCount(id: string): boolean {
  return id === 'like' || id === 'comment' || id === 'coin' || id === 'fav';
}

function parseRail(raw: string): StoryRailLayout | null {
  if (typeof raw !== 'string' || raw.length > 240) { return null; }
  const fields: string[] = raw.split('|');
  if (fields.length !== 5 || fields[0] !== '1' || ['custom', 'classic'].indexOf(fields[1]) < 0 ||
    ['auto', 'left', 'right'].indexOf(fields[2]) < 0 || ['open', 'closed'].indexOf(fields[3]) < 0) {
    return null;
  }
  const rows: string[] = fields[4].split(',');
  if (rows.length !== STORY_RAIL_IDS.length) { return null; }
  const seen: string[] = [];
  const buttons: StoryRailButton[] = [];
  for (let i = 0; i < rows.length; i++) {
    const parts: string[] = rows[i].split('.');
    const id: string = parts[0];
    if (parts.length !== 3 || STORY_RAIL_IDS.indexOf(id) < 0 || seen.indexOf(id) >= 0 ||
      ['pin', 'fold', 'hide'].indexOf(parts[1]) < 0 || ['count', 'name', 'off'].indexOf(parts[2]) < 0 ||
      (!storyRailHasCount(id) && parts[2] === 'count')) {
      return null;
    }
    seen.push(id);
    buttons.push({ id: id, placement: parts[1], caption: parts[2] });
  }
  return { custom: fields[1] === 'custom', side: fields[2], defaultExpanded: fields[3] === 'open', buttons: buttons };
}

export function normalizeStoryRailLayout(raw: string): string {
  return parseRail(raw) === null ? STORY_RAIL_DEFAULT : raw;
}

export function readStoryRailLayout(raw: string): StoryRailLayout {
  return parseRail(raw) ?? parseRail(STORY_RAIL_DEFAULT)!;
}

export function writeStoryRailLayout(layout: StoryRailLayout): string {
  const rows: string[] = layout.buttons.map((b: StoryRailButton): string => b.id + '.' + b.placement + '.' + b.caption);
  return normalizeStoryRailLayout(['1', layout.custom ? 'custom' : 'classic', layout.side,
    layout.defaultExpanded ? 'open' : 'closed', rows.join(',')].join('|'));
}

export function moveStoryRailButton(layout: StoryRailLayout, id: string, delta: number): void {
  const from: number = layout.buttons.findIndex((b: StoryRailButton): boolean => b.id === id);
  if (from < 0 || !Number.isFinite(delta)) { return; }
  const to: number = Math.max(0, Math.min(layout.buttons.length - 1, from + Math.round(delta)));
  if (to === from) { return; }
  const row: StoryRailButton = layout.buttons.splice(from, 1)[0];
  layout.buttons.splice(to, 0, row);
}

export function storyRailOnLeft(layout: StoryRailLayout, gripLeft: boolean): boolean {
  return !layout.custom || layout.side === 'auto' ? gripLeft : layout.side === 'left';
}

export function storyRailCaption(layout: StoryRailLayout, id: string): string {
  if (layout.custom) {
    for (let i = 0; i < layout.buttons.length; i++) {
      if (layout.buttons[i].id === id) { return layout.buttons[i].caption; }
    }
  }
  return storyRailHasCount(id) ? 'count' : 'name';
}

export function planStoryRail(layout: StoryRailLayout, expanded: boolean, canCoin: boolean): StoryRailPlan {
  const ids: string[] = [];
  let toggle: boolean = false;
  let labels: number = 0;
  let countLabels: number = 0;
  for (let i = 0; i < STORY_RAIL_IDS.length; i++) {
    const id: string = layout.custom ? layout.buttons[i].id : STORY_RAIL_IDS[i];
    const placement: string = layout.custom ? layout.buttons[i].placement : 'pin';
    if (placement === 'hide' || (id === 'coin' && !canCoin)) { continue; }
    if (placement === 'fold') {
      toggle = true;
      if (!expanded) { continue; }
    }
    ids.push(id);
    const caption: string = storyRailCaption(layout, id);
    if (caption !== 'off') { labels++; }
    if (caption === 'count') { countLabels++; }
  }
  return { ids: ids, toggle: toggle, slots: ids.length + (toggle ? 1 : 0), labels: labels, countLabels: countLabels };
}

// 普通视频和无投币入口的内容分开算，滑动过程中不重复分配数组。
export class StoryRailState {
  readonly layout: StoryRailLayout;
  readonly expanded: boolean;
  readonly normal: StoryRailPlan;
  readonly withoutCoin: StoryRailPlan;

  constructor(raw: string, expanded?: boolean) {
    this.layout = readStoryRailLayout(raw);
    this.expanded = expanded ?? this.layout.defaultExpanded;
    this.normal = planStoryRail(this.layout, this.expanded, true);
    this.withoutCoin = planStoryRail(this.layout, this.expanded, false);
  }
}
