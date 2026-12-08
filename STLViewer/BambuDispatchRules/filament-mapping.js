// Read-only preflight. No printer command and no inventory mutation.
import {createHash} from 'node:crypto';
import {sameFilamentColorFamily} from './filament-colors.js';
import {canonicalMachineModel} from './slicer-profiles.js';
const text = value => String(value ?? '').trim();
const color = value => {
  const hex = text(value).replace(/^#/, '').toUpperCase();
  return /^[0-9A-F]{6}([0-9A-F]{2})?$/.test(hex) ? hex.slice(0, 6) : null;
};
const material = value => text(value).toUpperCase();

export function materialRoutingIssues(model,native,rows,slots){
  const dual=['Bambu Lab H2D','Bambu Lab H2C'].includes(canonicalMachineModel(model));
  const issues=[];
  for(const row of rows){
    const slot=slots.find(s=>s.id===row.selectedSlotId);
    if(!slot)continue; // Missing selection is already reported by material preflight.
    const address=Number.isInteger(slot.amsId)&&Number.isInteger(slot.slotId)&&
      (dual?(slot.amsId>=0&&slot.amsId<=15&&slot.slotId>=0&&slot.slotId<=3||slot.amsId>=128&&slot.amsId<=135&&slot.slotId===0):
        slot.amsId>=0&&slot.amsId<=3&&slot.slotId>=0&&slot.slotId<=3);
    if(!address)issues.push(dual?'Diese AMS-Adresse wird vom H2-Start nicht unterstützt.':'Diese AMS-Adresse wird vom X1C-Start noch nicht unterstützt.');
    if(dual){
      const id=String(row.id),channel=/^(0|[1-9]\d*)$/.test(id)?Number(id):null;
      const nozzle=channel===null?null:native?.nozzleIds?.[channel];
      if(![0,1].includes(nozzle)||!Number.isInteger(slot.extruderId)||slot.extruderId!==nozzle)
        issues.push('AMS-Fach gehört zur anderen oder unbekannten physischen Düse. Passendes Fach wählen oder mit dieser Zuordnung neu slicen.');
    }
  }
  return [...new Set(issues)];
}

export function amsSlots(raw = {}) {
  const slots = [];
  for (const unit of Array.isArray(raw.ams?.ams) ? raw.ams.ams : []) {
    if (!unit || !/^\d+$/.test(text(unit.id))) continue;
    const amsId = Number(unit.id);
    if (!Number.isInteger(amsId) || amsId < 0 || amsId > 254) continue;
    // Bambu DevFilaSystemParser: AMS info bits 8..11 identify its bound
    // physical extruder (cloud/device right=0, left=1). Never infer from AMS ID.
    const binding=/^[0-9a-f]{1,8}$/i.test(text(unit.info))?(parseInt(unit.info,16)>>>8)&15:null;
    const extruderId=binding===0||binding===1?binding:null;
    for (const tray of Array.isArray(unit.tray) ? unit.tray : []) {
      if (!tray || !/^\d+$/.test(text(tray.id))) continue;
      const slotId = Number(tray.id);
      if (!Number.isInteger(slotId) || slotId < 0 || slotId > 3 || !text(tray.tray_type)) continue;
      slots.push({id: `${amsId}:${slotId}`, amsId, slotId,extruderId,
        material: material(tray.tray_type), color: color(tray.tray_color),
        filamentId: text(tray.tray_info_idx) || null,
        settingId: text(tray.setting_id) || null,
        spoolId: text(tray.tray_uuid) && !/^0+$/.test(text(tray.tray_uuid)) ? text(tray.tray_uuid) : null,
        reportedName: text(tray.tray_sub_brands) || null,
        // Only an RFID spool provides a meaningful remaining estimate.
        // Generic/custom slots often report zero even with a full spool.
        remainingPercent: /^[0-9a-f]{16,}$/i.test(text(tray.tray_uuid)) && !/^0+$/.test(text(tray.tray_uuid)) && Number.isInteger(tray.remain) && tray.remain>=0 && tray.remain<=100 ? tray.remain : null,
        label: `AMS ${amsId + 1} · Fach ${slotId + 1}`});
    }
  }
  return slots;
}

// A confirmation concerns this exact saved file and physical slot, not all PLA
// profiles. Only the server stores this signature after explicit user consent.
export function savedProfileSignature(artifactSHA256, filament, slot) {
  if (!/^[a-f0-9]{64}$/.test(artifactSHA256 ?? '') || !filament || !slot ||
      !text(filament.filamentId) || !color(filament.color) || !slot.color ||
      !material(filament.type) || material(filament.type) !== slot.material) return null;
  return createHash('sha256').update(JSON.stringify([
    artifactSHA256, text(filament.id), material(filament.type), color(filament.color),
    text(filament.filamentId), text(filament.settingId),
    slot.id, slot.material, slot.color, slot.filamentId ?? null, slot.settingId ?? null, slot.spoolId ?? null,slot.extruderId??null
  ])).digest('hex');
}

export function previewFilamentMapping({filaments = [], slots = [], assignments = [], fresh = false, savedArtifactSHA256 = null}) {
  const display = id => /^\d+$/.test(id) ? Number(id)+1 : id;
  const issues = [];
  const issue = (code, message, filamentId = null) => issues.push({code, message, filamentId});
  if (!fresh) issue('stale_ams', 'Die AMS-Belegung muss frisch und vollständig vom Drucker gelesen werden.');
  if (!filaments.length) issue('missing_filaments', 'Die Platte enthält keine auswertbaren Filamentangaben.');
  const selected = new Map();
  for (const assignment of assignments) {
    const id = text(assignment.filamentId);
    if (selected.has(id)) issue('duplicate_assignment', `Filament ${display(id)} wurde mehrfach zugeordnet.`, id);
    selected.set(id, assignment);
    if (!filaments.some(f => text(f.id) === id)) issue('unknown_filament', `Filament ${display(id)} gehört nicht zur Platte.`, id);
  }
  const seen = new Set();
  const rows = filaments.map(filament => {
    const id = text(filament.id), type = material(filament.type), sourceColor = color(filament.color);
    if (!id || seen.has(id)) issue('invalid_filament_id', 'Die Filament-IDs der Platte sind unvollständig oder mehrdeutig.', id);
    seen.add(id);
    if (!type || !sourceColor) issue('missing_metadata', `Material oder Farbe von Filament ${display(id)} fehlt.`, id);
    // Profile IDs are not inferred from vendor names, color or generic material names.
    const profileId = text(filament.filamentId), settingId = text(filament.settingId);
    const candidates = slots.filter(slot => type && slot.material === type);
    const exact = candidates.filter(slot => sourceColor && slot.color === sourceColor && profileId && slot.filamentId === profileId && (!settingId || slot.settingId === settingId));
    const explicit = selected.has(id);
    const slot = explicit ? slots.find(s => s.id === text(selected.get(id).slotId)) : exact.length === 1 ? exact[0] : null;
    // An incomplete/stale snapshot cannot prove that a physical tray vanished.
    // Report the refresh blocker once; diagnose missing slots only after a
    // fresh inventory arrived, rather than asking users to remap valid spools.
    if (!slot && fresh) issue(explicit ? 'unknown_slot' : 'selection_required', `Filament ${display(id)}: ${explicit ? 'AMS-Fach nicht vorhanden.' : 'Bitte ein eindeutiges AMS-Fach auswählen.'}`, id);
    if (slot && slot.material !== type) issue('material_color_conflict', `Filament ${display(id)}: Material passt nicht zu ${slot.label}.`, id);
    if (slot && (!sameFilamentColorFamily(slot.color,sourceColor) && selected.get(id)?.confirmColorChange !== true)) issue('color_confirmation_required', `Filament ${display(id)}: Abweichende Farbe in ${slot.label} ausdrücklich bestätigen.`, id);
    const profileDiffers = !!slot && (!profileId || slot.filamentId !== profileId || (settingId && slot.settingId !== settingId));
    const profileSignature = savedProfileSignature(savedArtifactSHA256, filament, slot);
    const savedProfileConfirmed = !!profileSignature && selected.get(id)?.savedProfileSignature === profileSignature;
    if (profileDiffers && !savedProfileConfirmed) {
      issue(profileSignature ? 'saved_profile_confirmation_required' : 'profile_requires_slicing', profileSignature
        ? `Filament ${display(id)}: Das Profil der Druckdatei unterscheidet sich vom AMS-Profil. Unveränderte Dateieinstellungen bewusst bestätigen oder mit einem anderen Profil neu slicen.`
        : `Filament ${display(id)}: Slicer-Profil fehlt oder weicht vom eingelegten Filament ab. Profil prüfen und gegebenenfalls neu slicen.`, id);
    }
    return {id, material: type, color: sourceColor, filamentId: profileId || null, settingId: settingId || null,
      savedProfileConfirmationAvailable: profileDiffers && !!profileSignature, savedProfileConfirmed,
      candidates, selectedSlotId: slot?.id ?? null, selection: slot ? explicit ? 'explicit' : 'exact_profile' : 'unresolved'};
  });
  return {valid: issues.length === 0, rows, issues, slots, startsPrint: false};
}
