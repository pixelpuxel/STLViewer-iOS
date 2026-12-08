// Matching visible shades is separate from material, profile and spool identity.
// Keep this policy aligned with FilamentColorFamily in the native client.
export function normalizedFilamentColor(value){
 const hex=String(value??'').replace(/^#/,'').toUpperCase();
 return /^[0-9A-F]{6}([0-9A-F]{2})?$/.test(hex)?hex.slice(0,6):null;
}
export function filamentColorFamily(value){
 const hex=normalizedFilamentColor(value);if(!hex)return null;
 const rgb=[0,2,4].map(index=>parseInt(hex.slice(index,index+2),16)/255);
 const [r,g,b]=rgb,high=Math.max(...rgb),low=Math.min(...rgb),delta=high-low;
 if(high<0.18)return 'black';
 if(delta<0.10)return high>0.88?'white':'gray';
 let hue=high===r?(g-b)/delta:high===g?2+(b-r)/delta:4+(r-g)/delta;
 hue=(hue*60+360)%360;
 // Rose and magenta are shades of the stock variant Pink. Saturated red
 // remains separate; a tiny blue bias in #FB02FF must not turn it violet.
 if(hue<15||hue>=345)return high>0.8&&low>0.2?'pink':'red';
 if(hue<45)return high<0.75?'brown':'orange';
 if(hue<70)return 'yellow';
 if(hue<165)return 'green';
 if(hue<200)return 'turquoise';
 if(hue<260)return 'blue';
 if(hue<295)return 'violet';
 return 'pink';
}
export function sameFilamentColorFamily(left,right){
 const a=normalizedFilamentColor(left),b=normalizedFilamentColor(right);
 return !!a&&!!b&&(a===b||filamentColorFamily(a)===filamentColorFamily(b));
}
