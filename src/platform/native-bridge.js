// Command and state mapping between the editor and the Humanoit macOS app.
// Kept free of DOM and CSS imports so it can be unit tested under Node.

const EDITABLE='input:not([type=range]):not([type=checkbox]):not([type=radio]):not([type=button]),textarea,select,[contenteditable]:not([contenteditable=false])'

/** Commands that mirror the File menu; they are ignored while the editor is busy. */
export const FILE_COMMANDS=new Set(['newProject','openProject','importFile','conformMesh','customMesh','renameProject',
  'save','saveAs','exportProject','closeProject','openRecent','openExternal','settings','changeEngine'])

/**
 * True while the editor is loading or a modal dialog is open (same rule as its keyboard shortcuts).
 * @param {{loading?: boolean}} ctx
 * @param {Document} doc
 */
export const isBusy=(ctx,doc)=>!!ctx.loading||!!doc.querySelector('dialog[open],.pg-floating-panel:popover-open')

/**
 * Walks every open project with unsaved changes through the editor's own save prompt.
 * @returns {Promise<boolean>} false when the user cancels
 */
export async function reviewUnsaved(ctx){
  // Re-read the projects on every pass: switching parks the active project,
  // so a snapshot's "current" flag goes stale after the first switch.
  const reviewed=new Set()
  for(;;){
    const next=ctx.files.projects().find(p=>!reviewed.has(p.session)&&
      (p.current?ctx.files.dirty()||!!ctx.hairPreview:p.modified))
    if(!next)return true
    reviewed.add(next.session)
    if(!next.current&&!await ctx.files.switchTo(next.session))return false
    if(!await ctx.files.guard())return false
  }
}

/**
 * Menu command handlers, keyed by the names the native menu sends.
 * @param {object} ctx editor context
 * @param {{doc: Document, showAbout: Function, openExternal: (token: string, name: string) => Promise<unknown>}} deps
 */
export function createCommands(ctx,{doc,showAbout,openExternal}){
  const editing=()=>!!doc.activeElement?.matches?.(EDITABLE)
  const history=(direction,name)=>{
    if(editing())return doc.execCommand(name)
    if(isBusy(ctx,doc))return false
    return ctx.travel(direction)
  }
  return {
    newProject:()=>ctx.files.fresh(),
    openProject:()=>ctx.files.show(),
    importFile:()=>ctx.importAny(),
    conformMesh:()=>ctx.conformMesh(),
    customMesh:()=>ctx.customMesh(),
    renameProject:()=>ctx.renameProject(),
    save:()=>ctx.files.save(),
    saveAs:()=>ctx.files.save(true),
    exportProject:()=>ctx.downloadProject(),
    closeProject:()=>ctx.files.close(),
    openRecent:file=>ctx.files.open({file}),
    openExternal:({token,name})=>openExternal(token,name),
    settings:()=>ctx.preferences(),
    changeEngine:()=>ctx.changeEngine(),
    help:()=>ctx.help(),
    licenses:()=>showAbout(),
    maximize:()=>ctx.maximize(),
    undo:()=>history(-1,'undo'),
    redo:()=>history(1,'redo'),
    reviewUnsaved:()=>reviewUnsaved(ctx)
  }
}

/**
 * The state the native menus and window need.
 * @param {object} ctx editor context
 * @param {Document} doc
 * @param {{projectFolderId: string}} options folder id of the local Projects directory
 */
export function snapshot(ctx,doc,{projectFolderId}){
  const projects=ctx.files.projects()
  const dirty=ctx.files.dirty()||!!ctx.hairPreview
  const origin=ctx.origin??{}
  return {
    ready:true,
    busy:isBusy(ctx,doc),
    name:ctx.s?.name??'',
    file:origin.file&&origin.folderId===projectFolderId?origin.file:null,
    dirty,
    unsaved:projects.filter(p=>p.current?dirty:p.modified).map(p=>p.name),
    mesh:ctx.s?.engine==='epic'
  }
}
