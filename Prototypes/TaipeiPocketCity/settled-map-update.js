// MapLibre still positions existing markers during gestures. Expensive pin
// collision/occlusion work can wait for its camera to settle on native hosts.
export function installSettledMapUpdate(map, update, settleCamera = false) {
  let removed = false;
  const refresh = () => {
    if (!removed && (!settleCamera || !map.isMoving())) update();
  };
  const event = settleCamera ? 'moveend' : 'move';
  map.on(event, refresh);
  map.on('idle', refresh); // Symbols may finish placement after moveend.
  map.once('remove', () => {
    removed = true;
    map.off(event, refresh);
    map.off('idle', refresh);
  });
  return refresh;
}
