declare const JSON: {
  parse(text: string): any;
  stringify(value: any): string;
};

function parseOpts(raw: string) {
  var opts: any = {};
  var pairs = raw.split(",");
  for (var i = 0; i < pairs.length; i++) {
    var kv = pairs[i].split(":");
    if (kv.length > 1) opts[kv[0].replace(/^\s+|\s+$/g, "")] = kv[1].replace(/^\s+|\s+$/g, "");
  }
  return opts
}

/**
 * ALL functions defined here are visible via the localhost service.
 */
export const host = {
  /**
   * @swagger
   *
   * /kill:
   *      get:
   *          description: This method is only there for debugging purposes.
   *                       For more information, please have a look at the index.js file.
   */
  kill: function () { },

  /**
   * @swagger
   * /yourNewFunction?param1={param1}&param2={param2}:
   *      get:
   *          description: Your new function, ready to be called!
   *          parameters:
   *              - name: param1
   *                description: Just a sample parameter
   *                in: path
   *                type: string
   *              - name: param2
   *                description: Just another sample parameter
   *                in: path
   *                type: string
   */
  yourNewFunction: function (param1, param2) {
    alert(param1 + " " + param2);
  },

  save: function () {
    return app.project.save();
  },

  getLocale: function () {
    return app.isoLanguage;
  },

  applyEffectOnAllSelectedClips: function (effectName: string) {
    const comp = app.project.activeItem;
    if (!(comp && comp instanceof CompItem)) {
      alert("No active composition.");
      return false;
    }

    const selectedLayers = comp.selectedLayers;
    if (selectedLayers.length === 0) {
      alert("No layers selected.");
      return false;
    }

    app.beginUndoGroup("Apply Effect: " + effectName);

    for (let i = 0; i < selectedLayers.length; i++) {
      const layer = selectedLayers[i];

      if (!(layer instanceof AVLayer)) continue; // skip cameras/lights, etc.

      const effectsGroup = layer.property("ADBE Effect Parade") as PropertyGroup;
      if (!effectsGroup) continue;

      let newEffect: PropertyGroup | null = null;
      try {
        switch (effectName) {
          case "Transform":
            newEffect = effectsGroup.addProperty("ADBE Geometry2") as PropertyGroup;
            break;
          default:
            newEffect = effectsGroup.addProperty(effectName) as PropertyGroup;
            break;
        }

      } catch (e) {
        alert("Effect not found or could not be applied: " + effectName);
        continue;
      }

      if (!newEffect) {
        alert("Effect lookup succeeded but nothing was actually added for: " + effectName);
        continue;
      }

      switch (effectName) {
        case "Transform": {
          const uniformProp = (newEffect as PropertyGroup).property("Uniform Scale") as Property<BooleanType>;
          if (uniformProp) uniformProp.setValue(true);
          break;
        }
      }
    }

    app.endUndoGroup();
    return true;
  },

  listEffectsOnSelectedClip: function () {
    const comp = app.project.activeItem;
    if (!(comp && comp instanceof CompItem)) {
      alert("No active composition.");
      return;
    }

    const selectedLayers = comp.selectedLayers;
    if (selectedLayers.length === 0) {
      alert("No layer selected");
      return;
    }

    const layer = selectedLayers[0];
    if (!(layer instanceof AVLayer)) {
      alert("Selected layer type has no effects.");
      return;
    }

    const effectsGroup = layer.property("ADBE Effect Parade") as PropertyGroup;
    if (!effectsGroup) {
      alert("No effects group found on this layer.");
      return;
    }

    let effectsList = "Effects on layer \"" + layer.name + "\":\n";

    for (let i = 1; i <= effectsGroup.numProperties; i++) {
      const effect = effectsGroup.property(i) as PropertyGroup;
      effectsList += i + ": " + effect.name + " (matchName: " + effect.matchName + ")\n";
    }

    alert(effectsList);
  },

  anchorToPosition: function (): boolean {
    const comp = app.project.activeItem;
    if (!(comp && comp instanceof CompItem)) {
      return false;
    }

    const selectedLayers = comp.selectedLayers;

    // bail if nothing or more than one layer selected
    if (selectedLayers.length === 0 || selectedLayers.length > 1) {
      return false;
    }

    const layer = selectedLayers[0];
    if (!(layer instanceof AVLayer)) {
      return false;
    }

    const effectsGroup = layer.property("ADBE Effect Parade") as PropertyGroup;
    if (!effectsGroup) {
      return false;
    }

    // find all "Transform" effects on the layer
    const transformEffects: PropertyGroup[] = [];
    for (let i = 1; i <= effectsGroup.numProperties; i++) {
      const effect = effectsGroup.property(i) as PropertyGroup;
      if (effect.name === "Transform") {
        transformEffects.push(effect);
      }
    }

    // bail if no or more than one Transform effect
    if (transformEffects.length === 0 || transformEffects.length > 1) {
      return false;
    }

    const transform = transformEffects[0];
    let anchorPointProp: Property<TwoDType | ThreeDType> | null = null;
    let positionProp: Property<TwoDType | ThreeDType> | null = null;

    for (let p = 1; p <= transform.numProperties; p++) {
      const prop = transform.property(p) as Property<TwoDType | ThreeDType>;
      if (prop.name === "Anchor Point") {
        anchorPointProp = prop;
      } else if (prop.name === "Position") {
        positionProp = prop;
      }
    }

    if (!anchorPointProp || !positionProp) {
      return false;
    }

    const anchorValue = anchorPointProp.value;

    app.beginUndoGroup("Sync Transform Anchor to Position");
    positionProp.setValue(anchorValue);
    app.endUndoGroup();

    return true;
  },

  isSelected: function (): boolean {
    const comp = app.project.activeItem;
    if (!(comp && comp instanceof CompItem)) {
      return false;
    }

    return comp.selectedLayers.length > 0;
  },

  isSelectedSingle: function (): boolean {
    const comp = app.project.activeItem;
    if (!(comp && comp instanceof CompItem)) {
      return false;
    }

    return comp.selectedLayers.length == 1;
  },

  isSelectedMultiple: function (): boolean {
    const comp = app.project.activeItem;
    if (!(comp && comp instanceof CompItem)) {
      return false;
    }

    return comp.selectedLayers.length > 1;
  },

  isPanelOpen: function () {
    return true;
  },

  getRegistryJSON: function (): any {
    var entries = [];
    for (var key in host) {
      if (typeof host[key] !== "function") continue;

      // strip comments, then grab what's between the first ( and )
      var src = host[key].toString().replace(/\/\*[\s\S]*?\*\/|\/\/.*$/mg, "");
      var m = src.match(/\(([^)]*)\)/);
      var names = (m && m[1]) ? m[1].match(/[^\s,]+/g) : null;
      names = names || [];

      var params = [];
      for (var i = 0; i < names.length; i++) {
        params.push('{"name":"' + names[i] + '","type":"string","required":true}');
      }
      entries.push('"' + key + '":{"params":[' + params.join(",") + ']}');
    }
    return "{" + entries.join(",") + "}";
  },

  setViewerZoom: function (zoom: string) {
    try {
      const viewer = app.activeViewer;
      if (!viewer) return false;

      viewer.setActive();
      const n = Number(zoom);
      if (isNaN(n) || n < 1 || n > 1600) return false;
      viewer.views[0].options.zoom = n / 100;
      return true;
    } catch (e) {
      return false;
    }
  },

  /**
   * @param {String} [targetNames] a comma delimitted list of all pre-comp names you wish to replace
   * @param {String} [sequenceName] the name of the sequence you wish to replace the targets with
   */
  replaceSeqWithSequence: function (targetNames: string, sequenceName: string) {
    app.beginUndoGroup("Replace Linked Comps with " + sequenceName);

    // Split the comma-delimited string into a trimmed array, dropping empties
    const targetList: string[] = [];
    const parts = targetNames.split(",");
    for (let p = 0; p < parts.length; p++) {
      const trimmed = parts[p].replace(/^\s+|\s+$/g, ""); // ExtendScript has no String.trim()
      if (trimmed !== "") targetList.push(trimmed);
    }

    function isTarget(name: string) {
      for (let i = 0; i < targetList.length; i++) {
        if (name === targetList[i]) return true;
      }
      return false;
    }

    // Find the replacement comp
    let replacement: CompItem | null = null;
    for (let i = 1; i <= app.project.numItems; i++) {
      const it = app.project.item(i);
      if (it instanceof CompItem && it.name === sequenceName) {
        replacement = it;
        break;
      }
    }
    if (!replacement) {
      app.endUndoGroup();
      alert("Couldn't find a comp named '" + sequenceName + "'.");
      return;
    }

    let count = 0;
    for (let c = 1; c <= app.project.numItems; c++) {
      const comp = app.project.item(c);
      if (!(comp instanceof CompItem) || comp === replacement) continue;

      for (let l = 1; l <= comp.numLayers; l++) {
        const layer = comp.layer(l);
        if (!(layer instanceof AVLayer)) continue;

        const src = layer.source;
        if (src instanceof CompItem && isTarget(src.name)) {
          layer.replaceSource(replacement, true);
          count++;
        }
      }
    }

    app.endUndoGroup();
    alert("Replaced " + count + " layer(s).");
  },

  /**
   * Set temporal and/or spatial interpolation on all selected keyframes
   * in the active comp.
   *
   * opts = {
   *   temporal:   "LINEAR" | "BEZIER" | "HOLD" | null,   // null = leave alone
   *   temporalIn: same as above (optional override for the in side)
   *   temporalOut: same as above (optional override for the out side)
   *   temporalMode: "AUTO" | "CONTINUOUS" | "MANUAL" | null, // only used if BEZIER
   *   spatial:    "LINEAR" | "BEZIER" | null,            // spatial props only
   *   spatialMode: "AUTO" | "CONTINUOUS" | "MANUAL" | null // only used if BEZIER
   * }
 */
  setSelectedKeyInterpolation(jsonStr: string): string {
    try {
      var opts = parseOpts(jsonStr);
    } catch (e: any) {
      return "Error: invalid options JSON (" + e.toString() + ")";
    }

    var comp: any = app.project.activeItem;
    if (!comp || !comp.selectedProperties) return "Error: no active comp";

    var KIT: any = KeyframeInterpolationType;
    var map: any = { LINEAR: KIT.LINEAR, BEZIER: KIT.BEZIER, HOLD: KIT.HOLD };

    function resolve(v: any): any {
      return v && map[v] ? map[v] : null;
    }

    var tIn = resolve(opts.temporalIn || opts.temporal);
    var tOut = resolve(opts.temporalOut || opts.temporal);
    var sType =
      opts.spatial === "LINEAR" || opts.spatial === "BEZIER" ? opts.spatial : null;

    var props: any[] = comp.selectedProperties;
    var keysChanged = 0;
    var propsChanged = 0;

    app.beginUndoGroup("Set Keyframe Interpolation");
    try {
      for (var p = 0; p < props.length; p++) {
        var prop: any = props[p];
        if (prop.propertyType !== PropertyType.PROPERTY) continue;
        if (!prop.numKeys || prop.numKeys < 1) continue;

        var sel: number[] = prop.selectedKeys;
        if (!sel || sel.length === 0) continue;
        propsChanged++;

        for (var k = 0; k < sel.length; k++) {
          var idx = sel[k];

          // ---- Temporal ----
          if (tIn || tOut) {
            var curIn = prop.keyInInterpolationType(idx);
            var curOut = prop.keyOutInterpolationType(idx);
            try {
              prop.setInterpolationTypeAtKey(idx, tIn || curIn, tOut || curOut);
            } catch (e) { }

            if ((tIn === KIT.BEZIER || tOut === KIT.BEZIER) && opts.temporalMode) {
              try {
                if (opts.temporalMode === "AUTO") {
                  prop.setTemporalAutoBezierAtKey(idx, true);
                } else if (opts.temporalMode === "CONTINUOUS") {
                  prop.setTemporalContinuousAtKey(idx, true);
                } else if (opts.temporalMode === "MANUAL") {
                  prop.setTemporalAutoBezierAtKey(idx, false);
                  prop.setTemporalContinuousAtKey(idx, false);
                }
              } catch (e) { }
            }
          }

          // ---- Spatial (after temporal so it wins) ----
          if (sType && prop.isSpatial) {
            try {
              if (sType === "LINEAR") {
                var dims = prop.value && prop.value.length ? prop.value.length : 2;
                var zero: number[] = [];
                for (var d = 0; d < dims; d++) zero.push(0);
                prop.setSpatialAutoBezierAtKey(idx, false);
                prop.setSpatialContinuousAtKey(idx, false);
                prop.setSpatialTangentsAtKey(idx, zero, zero);
              } else if (opts.spatialMode === "CONTINUOUS") {
                prop.setSpatialContinuousAtKey(idx, true);
              } else if (opts.spatialMode === "MANUAL") {
                prop.setSpatialAutoBezierAtKey(idx, false);
              } else {
                prop.setSpatialAutoBezierAtKey(idx, true);
              }
            } catch (e) { }
          }
          keysChanged++;
        }
      }
    } finally {
      app.endUndoGroup();
    }

    return keysChanged === 0
      ? "No selected keyframes found"
      : "Updated " + keysChanged + " keyframe(s) on " + propsChanged +
      " propert" + (propsChanged === 1 ? "y" : "ies");
  }
};
