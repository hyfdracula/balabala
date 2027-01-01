export interface CourseStageLayout {
  split: boolean;
  height: number;
}

/** 用实际可用区域（已扣除顶栏及安全区），竖向至少留半屏给课程目录。 */
export function resolveCourseStageLayout(width: number, height: number): CourseStageLayout {
  const split = width >= 600 && width > height;
  return { split: split, height: split ? height : Math.min(width * 9 / 16, height / 2) };
}
