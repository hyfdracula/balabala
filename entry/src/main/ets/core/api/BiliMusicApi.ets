import { VideoBgmTrack, VideoCardItem } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import {
  API_PATH_BGM_DETAIL,
  API_PATH_BGM_MULTIPLE,
  API_PATH_BGM_RECOMMEND,
  VideoBgmArtist,
  VideoBgmDetail,
  parseBgmDetailPayload,
  parseBgmMultipleTracks,
  parseBgmRecommendVideos
} from './BiliMusicHelpers';

export {
  API_PATH_BGM_DETAIL,
  API_PATH_BGM_MULTIPLE,
  API_PATH_BGM_RECOMMEND,
  BGM_DETAIL_H5_BASE,
  VideoBgmArtist,
  VideoBgmDetail,
  buildBgmJumpUrl,
  buildBgmSearchKeyword,
  formatBgmCopyText,
  formatBgmDisplayTitle,
  formatBgmEntryLabel,
  formatBgmEntrySubtitle,
  mergeVideoBgmTrackLists,
  normalizeBgmImgUrl,
  normalizeBgmTitle,
  parseBgmDetailPayload,
  parseBgmMultipleTracks,
  parseBgmRecommendVideos,
  parseBgmTrackFromPlayerV2,
  resolveBgmInitialTrackIndex,
  shouldFetchVideoBgmList,
  shouldShowVideoBgmEntry
} from './BiliMusicHelpers';

/**
 * 发现视频音乐（BGM 识别列表、单曲详情与同款配乐视频）API 封装。
 */
export class BiliMusicApi {
  /** 拉取当前视频（aid + cid）识别出的全部背景音乐列表 */
  static async fetchVideoBgmList(aid: number, cid: number): Promise<VideoBgmTrack[]> {
    const safeAid: number = Math.floor(aid);
    const safeCid: number = Math.floor(cid);
    if (safeAid <= 0 || safeCid <= 0) {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + API_PATH_BGM_MULTIPLE,
      {
        'aid': String(safeAid),
        'cid': String(safeCid)
      }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    return parseBgmMultipleTracks(res.raw, safeAid, safeCid);
  }

  /** 拉取指定 music_id（如 MA...）的音乐元数据详情 */
  static async fetchBgmDetail(musicId: string): Promise<VideoBgmDetail | null> {
    const cleanId: string = musicId.trim();
    if (cleanId === '') {
      return null;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + API_PATH_BGM_DETAIL,
      { 'music_id': cleanId }
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    return parseBgmDetailPayload(res.raw, cleanId);
  }

  /** 拉取使用同一首背景音乐的推荐视频列表 */
  static async fetchBgmRecommendVideos(musicId: string, maxItems: number = 36): Promise<VideoCardItem[]> {
    const cleanId: string = musicId.trim();
    if (cleanId === '') {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + API_PATH_BGM_RECOMMEND,
      { 'music_id': cleanId }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    return parseBgmRecommendVideos(res.raw, maxItems);
  }
}
