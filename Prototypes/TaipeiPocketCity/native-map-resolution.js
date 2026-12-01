// Sharpen native labels and silhouettes without rendering at an unbounded
// device DPR. Recovery stays at its existing <=1x raster load.
export const nativePixelBudget = 1_400_000;
export function nativeMapPixelRatio(width, height, dpr, reducedLoad = false) {
  const deviceRatio = Number.isFinite(dpr) && dpr > 0 ? dpr : 1;
  const cap = reducedLoad ? 1 : 2;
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
