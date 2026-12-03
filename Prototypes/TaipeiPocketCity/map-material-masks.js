// Decode only the mask that can be selected. City material takes precedence;
// a shared atlas is a fallback, not another simultaneous decoded image.
export async function loadMapMaterialMasks(loadImage, hasCityMaterial, hybrid) {
  if(hasCityMaterial){
    for(const path of ['./data/city170-material.png','./data/city-streets/material-mask.png']){
      const cityMask=await loadImage(path).catch(()=>null);
      if(cityMask)return {cityMask,sharedMask:null};
    }
  }
  const sharedMask=await loadImage(hybrid?'./data/street-hybrid-material-mask.png':'./data/street-atlas-material-mask.png').catch(()=>null);
  return {cityMask:null,sharedMask};
}
