/// 岩缝几何拟合的调参常数。
///
/// 实现代码（含各拆分文件）统一引用本类；业务与测试代码也直接使用
/// `SeamGeometryConfig.<名称>`（不再经 SeamGeometryFitter 转发）。
abstract final class SeamGeometryConfig {
  // ---- 分段 ----
  /// 方向检测的滞后窗口：取过去 10 秒的位移方向作为局部攀爬方向。
  static const directionLag = Duration(seconds: 10);

  /// 位移窗口短于该时长时方向被摆动主导、不可信，不参与比较与参考积累。
  static const minDirectionWindow = Duration(seconds: 7);

  /// 段内积累够该数量的方向样本后才开始判定方向偏离（参考方向已稳定）。
  static const minDirectionSamples = 5;

  /// 局部方向偏离段内平均方向超过该角度算作方向偏离。
  static const directionSplitDegrees = 30.0;

  /// 采样到当前段拟合平面的距离超过该值（米）算作残差偏离。
  static const residualThreshold = 0.5;

  /// 面内（沿墙）距离在「已观测区」距离中的权重：垂距为主信号，沿同一
  /// 面墙的横向找缝是同一缝上的正常移动，沿面分量按半权计入（等效沿面
  /// 容差为垂距阈值的 2 倍）。
  static const alongWallWeight = 0.5;

  /// 偏离持续超过该时长且偏离区间自身可稳定拟合另一套几何时认定换缝。
  static const deviationDuration = Duration(seconds: 3);

  /// 偏离持续超过该时长无论是否成稳定几何都切分（兜底）。
  static const maxDeviationDuration = Duration(seconds: 15);

  /// 位移小于该长度时方向无意义（停顿/抖动），不参与方向比较。
  static const minDirectionLength = 0.02;

  /// 段内有效采样达到该数量后才开始维护拟合几何（用于残差校验）。
  static const minPlaneFitSamples = 20;

  /// 拟合几何每隔多少有效采样重拟合一次（跟踪段内缓慢变化）。
  static const planeRefreshInterval = 30;

  /// 偏离区间达到该采样数才尝试对其自身做稳定拟合（判定换缝用）。
  static const deviationFitSamples = 12;

  // ---- 模型可信度 ----
  /// 一个缝段参与拟合的最少有效采样数。
  static const minSegmentSamples = 15;

  /// 双面模型每一侧的最少内点数。
  static const minSidePoints = 5;

  /// 双面内点合计占段内有效采样的最低比例。
  static const minInlierFraction = 0.7;

  /// 面倾角有效域下限：45° 与以下是可站立的平台，不是墙。产品裁定：45°
  /// 台阶按「面」判定——拟合出的任何一面 ≤45° 即平台，该面无效；缝线
  /// 倾角本身没有 45° 下限（两面 84.5°/69.1° 的陡壁可以形成 42.06° 的
  /// 缝线，仍可蹭）。轴线单独拟合（贴死缝）不按轴判平台：墙面倾角未知。
  static const minFaceInclinationDeg = 45.0;

  /// 截面射线内点距离阈值（米）：理想记录恰好落在碰撞偏移后的射线上。
  static const inlierDistance = 0.06;

  /// RANSAC 迭代次数。
  static const ransacIterations = 48;

  /// V 形联合拟合的交替指派-重拟合轮数。
  static const alternationRounds = 3;

  /// 截面点云 PCA 第一特征值低于该值（m²）视为集中一点，无方向信息。
  static const minCrossSectionSpread = 0.001;

  /// 直线模型（贴死缝）参与竞争的门槛：截面点云 λ2/λ1 低于该比例、或点云
  /// 集中一点时才尝试直线模型。它只用于直线候选的准入，不对双面拟合做
  /// 预过滤——双面 V 形拟合总是先实际尝试，再按可信度竞争（开口越大的
  /// 浅缝 λ2/λ1 越小，预过滤会把最好的双面缝滤掉）。
  static const lineSpreadFraction = 0.003;

  /// 双面模型每一侧沿射线的展开（m²，方差）——评分里的置信项基准：展开
  /// 越大该侧证据越强（见 [spreadScore]）。它不再是一票否决的硬门槛；
  /// 硬门槛是更低的 [minSideSpreadConfidence]（沿面毫无移动的退化侧）。
  static const minSideSpread = 0.002;

  /// 双面模型每一侧沿射线的展开置信下限（m²，方差，约 2 厘米标准差）：
  /// 低于它该侧沿面几乎没有移动，射线方向与交点位置都不可信，不构成
  /// 一面。介于它与 [minSideSpread] 之间的展开只作为置信项进入评分——
  /// 覆盖率与残差都优秀时，较小的展开（真实浅缝记录的第二面可以只有
  /// 0.001 m²）不抹掉一个无歧义的双面拟合（两平面 RMS 2.77mm）。
  static const minSideSpreadConfidence = 0.0005;

  /// 重采样稳定性：坡度波动超过该值视为数据不足。
  static const inclinationToleranceDeg = 5.0;

  /// 重采样稳定性：夹角波动超过该值视为数据不足。
  static const angleStabilityDegrees = 10.0;

  /// 2D 截面路径统一的近平行口径（叉积≈正弦，0.035 ≈ 2.01°）：低于它
  /// 两条截面迹线与平行不可区分——迹线方向的重拟合噪声约 0.5–1.5°（内点
  /// 散布的相关性倾斜 PCA 方向）。用于两处：[intersect2d] 的平行退化下限
  /// （近平行走确认平行路径，两面平行输出夹角 0°）与稳定性比较
  /// [displayedSeamAngleDeg] 的显示角下限（同一口径，3° 候选在拟合与
  /// 稳定性两处都按 177° 计，不再一边 177° 一边 0°）。3D 法向直接采信
  /// 交线的入口另用更强的 [minAxisCross]。
  static const nearParallelCross2d = 0.035;

  /// 两壁交线强度门槛：两面法向叉积低于该值（夹角 <5.74°，叉积≈正弦）
  /// 时交线方向误差被 1/sin(夹角) 放大——用于两处「直接采信交线」的
  /// 入口：交线轴候选（[fitSegmentRanges]，倾斜截面会放大表观开口）与
  /// 双壁直接候选（[fitDualPlanesCandidate]）。截面 V 形路径的交点
  /// 可信度不由此门槛判定：[intersect2d] 只设平行退化下限（
  /// [nearParallelCross2d]），浅开口交点由两侧采样分离度（仅近平行
  /// 候选）、残差与重拟合稳定性判定（见 [fitIntersectingFaces]）。
  static const minAxisCross = 0.1;

  /// 3D 平面拟合：面内第二方向的最小方差（约 6 厘米标准差）。
  static const minPlaneSpread = 0.004;

  /// 两面联合拟合优化后的面内展开置信下限（约 2 厘米标准差）。真实深缝
  /// 记录的第二面展开可以只有 0.0033 m²——旧的 0.004 初始化门槛把两壁交
  /// 线轴整个否决；现在展开只在优化后作置信条件（[minPlaneSpread] 仍用于
  /// 流式残差校验等要求两面都可信的场合）。
  static const minPlaneSpreadConfidence = 0.0005;

  /// 两线近平行时判定为两面的最小分离度（米）。
  static const minParallelSeparation = 0.1;

  /// 截面两射线（按内点定向后）的近平行夹角下限：夹角低于它时交点在
  /// 数据区外远处（距离 ≈ 迹线间距/sin(夹角)），交点位置不可信——两面
  /// 可分辨性检查（[minParallelSeparation]）只对这类窄开口候选执行；
  /// 夹角更大（含宽开口浅缝，两射线反向）时交点在数据区内或附近，由
  /// 残差与重拟合稳定性判定。
  static const nearParallelRayAngleDeg = 30.0;

  /// 3D 单面最少内点数。
  static const minFacePoints = 3;
}
