import {dentalSettings} from '../portrait/head-properties.js'

/**
 * Starts a project from a starter body defined by a full raw identity.
 * Petite keeps its own measured fit in survey/petite-fit.js.
 * @param {object} s new project state
 * @param {{sourceRaw: number[], detail?: object, whiteness?: number, skinBodyDefinition?: number}} recipe
 */
export function starterCard(s,recipe){
  if(recipe.whiteness!=null)s.look.creatorDental=dentalSettings({Whiteness:recipe.whiteness})
  if(recipe.skinBodyDefinition!=null)s.look.skinBodyDefinition=recipe.skinBodyDefinition
  s.sourceRaw=recipe.sourceRaw.slice()
  s.ranges.showMeasurements=false
  s.custom=true
  s.detail=structuredClone(recipe.detail??{})
  return s
}

/**
 * Applies a recipe's per-garment fit overrides (keyed by garment preset id).
 * @param {object} s project state with a wardrobe
 * @param {Record<string, object>} [fits]
 */
export function applyGarmentFit(s,fits={}){
  for(const item of s.wardrobe?.items??[]){
    const fit=fits[item.preset]
    if(fit)Object.assign(item.regions.whole.fit,fit)
  }
  return s
}
