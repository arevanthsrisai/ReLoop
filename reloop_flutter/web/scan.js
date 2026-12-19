let classifier;
function loadScript(src) {
  return new Promise((resolve,reject)=>{const el=document.createElement('script');el.src=src;el.onload=resolve;el.onerror=reject;document.head.appendChild(el)});
}
window.identifyWaste=async function(url){
  if(!window.tf) await loadScript('https://cdn.jsdelivr.net/npm/@tensorflow/tfjs@4.22.0/dist/tf.min.js');
  if(!window.mobilenet) await loadScript('https://cdn.jsdelivr.net/npm/@tensorflow-models/mobilenet@2.1.1/dist/mobilenet.min.js');
  classifier ||= await mobilenet.load({version:2,alpha:1});
  const image=new Image();image.src=url;await image.decode();
  const [best]=await classifier.classify(image);
  const rules=[[/water bottle|pop bottle/i,'PET'],[/wine bottle|beer bottle|goblet|jar/i,'Glass'],[/carton|cardboard/i,'Cardboard'],[/paper towel|envelope|notebook/i,'Paper'],[/milk can|frying pan/i,'Steel'],[/beer can|soda can/i,'Aluminium']];
  const guess=best.probability>=0.15 && rules.find(([r])=>r.test(best.className));
  return JSON.stringify({material:guess?guess[1]:'',description:`MobileNet: ${best.className} (${Math.round(best.probability*100)}% object confidence). ${guess?'Verify material and recycling code.':'Choose the material manually.'}`});
};
