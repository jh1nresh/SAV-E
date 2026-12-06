/**
 * Single source of truth for Mainland China coordinate classification across
 * `publicDiscovery.ts` (GCJ-02 <-> WGS-84), `placePhotoProxy.ts` (AMap routing),
 * `savedPlaceLimit.ts` (cross-datum dedup), and `assistantQuery.ts` (grounding).
 *
 * Uses an explicit Mainland China land/coast polygon + Hainan Island box, minus
 * Taiwan/Kinmen/Matsu, Macau SAR (excluding Zhuhai Gongbei), and an explicit
 * Shenzhen River / Deep Bay Hong Kong SAR polygon (keeping urban Shenzhen
 * Futian/Luohu/Nanshan/Shekou/Wenjindu/Shatoujiao in Mainland China while
 * excluding Seoul, Fukuoka, Okinawa, Hanoi, Chiang Mai, New Delhi, and HK/MO/TW).
 */

type LatLonPoint = readonly [latitude: number, longitude: number];

const MAINLAND_CHINA_POLYGON: readonly LatLonPoint[] = [
  // Northeast (Heilongjiang / Jilin / Liaoning)
  [53.56, 121.5],
  [52.9, 126.0],
  [48.4, 134.8],
  [45.0, 133.5],
  [42.42, 130.65],
  [41.4, 128.1],
  [40.05, 124.5],
  [39.8, 124.2],
  [38.8, 121.85],
  // East & South Coast (Shandong -> Pearl River Delta -> Guangxi; spans Bohai Bay
  // and near-shore East China Sea west of 122.8° while staying west of KR/JP/Okinawa)
  [37.55, 122.8],
  [36.75, 122.65],
  [36.0, 121.5],
  [35.0, 121.6],
  [32.0, 122.4],
  [31.2, 122.5],
  [30.0, 122.5],
  [27.0, 122.0],
  [25.6, 121.6],
  [25.4, 119.85],
  [23.6, 117.6],
  [22.6, 115.2],
  [22.55, 114.6],
  [22.15, 114.2],
  [22.1, 113.5],
  [21.4, 111.0],
  [20.2, 110.5],
  [20.2, 109.9],
  [21.1, 109.7],
  [21.45, 108.05],
  // Southwest Border (Vietnam / Laos / Myanmar / Bhutan / Nepal / India)
  [21.55, 108.0],
  [22.4, 106.7],
  [22.85, 105.3],
  [22.5, 103.95],
  [22.4, 102.15],
  [21.15, 101.6],
  [21.5, 100.0],
  [23.9, 98.7],
  [24.0, 97.6],
  [25.5, 98.2],
  [28.2, 97.35],
  [27.8, 92.0],
  [27.4, 88.9],
  [28.0, 86.0],
  [30.2, 81.2],
  [32.5, 78.9],
  [35.5, 77.5],
  [37.0, 74.9],
  // Northwest & North Border (Xinjiang / Inner Mongolia)
  [39.5, 73.5],
  [41.2, 78.0],
  [44.8, 80.0],
  [47.2, 83.0],
  [49.15, 87.5],
  [45.0, 91.0],
  [42.6, 96.5],
  [41.6, 104.5],
  [42.5, 110.0],
  [44.0, 112.0],
  [45.5, 116.5],
  [47.0, 119.8],
  [49.5, 116.5],
  [50.2, 119.2],
];

const HONG_KONG_SAR_POLYGON: readonly LatLonPoint[] = [
  [22.465, 113.86],
  [22.49, 113.995],
  [22.515, 114.065],
  [22.528, 114.115],
  [22.538, 114.135],
  [22.55, 114.165],
  [22.552, 114.225],
  [22.555, 114.3],
  [22.46, 114.445],
  [22.15, 114.445],
  [22.15, 113.835],
  [22.38, 113.835],
];

function pointInPolygon(latitude: number, longitude: number, polygon: readonly LatLonPoint[]): boolean {
  let inside = false;
  for (let i = 0, j = polygon.length - 1; i < polygon.length; j = i, i += 1) {
    const [yi, xi] = polygon[i]!;
    const [yj, xj] = polygon[j]!;
    const intersects = (yi > latitude) !== (yj > latitude)
      && longitude < ((xj - xi) * (latitude - yi)) / (yj - yi) + xi;
    if (intersects) inside = !inside;
  }
  return inside;
}

export function isInsideHongKongSAR(latitude: number, longitude: number): boolean {
  if (latitude < 22.15 || latitude > 22.56 || longitude < 113.83 || longitude > 114.45) {
    return false;
  }
  return pointInPolygon(latitude, longitude, HONG_KONG_SAR_POLYGON);
}

export function isInsideMacauSAR(latitude: number, longitude: number): boolean {
  return latitude >= 22.105 && latitude <= 22.215 && longitude >= 113.525 && longitude <= 113.6;
}

export function isInsideTaiwanOrOutlyingIslands(latitude: number, longitude: number): boolean {
  return (
    (latitude >= 21.75 && latitude <= 25.45 && longitude >= 119.3 && longitude <= 122.3)
    || (latitude >= 24.38 && latitude <= 24.53 && longitude >= 118.2 && longitude <= 118.5)
    || (latitude >= 25.94 && latitude <= 26.4 && longitude >= 119.88 && longitude <= 120.55)
  );
}

export function isInsideMainlandChinaTerritory(latitude: number, longitude: number): boolean {
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
    return false;
  }
  if (latitude < 18.1 || latitude > 53.6 || longitude < 73.4 || longitude > 135.1) {
    return false;
  }
  if (
    isInsideTaiwanOrOutlyingIslands(latitude, longitude)
    || isInsideHongKongSAR(latitude, longitude)
    || isInsideMacauSAR(latitude, longitude)
  ) {
    return false;
  }
  // Hainan Island
  if (latitude >= 18.1 && latitude <= 20.18 && longitude >= 108.58 && longitude <= 111.1) {
    return true;
  }
  return pointInPolygon(latitude, longitude, MAINLAND_CHINA_POLYGON);
}
