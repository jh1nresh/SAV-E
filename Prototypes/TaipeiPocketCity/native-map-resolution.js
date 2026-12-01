// Bound native raster load before the first resource-loss recovery.
// A 1.5x cap uses 43.75% fewer pixels than 2x at the same viewport size.
export const nativePixelBudget = 1_400_000;
export function nativeMapPixelRatio(width, height, dpr, reducedLoad = false) {
  const deviceRatio = Number.isFinite(dpr) && dpr > 0 ? dpr : 1;
  const cap = reducedLoad ? 1 : 1.5;
  if (![width, height].every(value => Number.isFinite(value) && value > 0)) {
    return Math.min(deviceRatio, reducedLoad ? 1 : 1.5);
  }
  return Math.min(deviceRatio, cap, Math.sqrt(nativePixelBudget / width / height));
}

export function installNativeMapResolution(map, stage, dpr, reducedLoad) {
  const resize = () => {
    const ratio = nativeMapPixelRatio(stage.clientWidth, stage.clientHeight, dpr(), reducedLoad);
    // setPixelRatio triggers another resize; equality prevents reallocation loops.
    if (Math.abs(map.getPixelRatio() - ratio) > 1e-6) map.setPixelRatio(ratio);
  };
  map.on('resize', resize);
  map.once('remove', () => map.off('resize', resize));
}
