// eslint-disable-next-line @typescript-eslint/no-require-imports
const aeModule: any = require("aftereffects");
// The official docs show `require("aftereffects")` being the app itself, but at least in 27.1 the app is `.app`.
// Support both so a future fix by Adobe doesn't break this.
const app: any = aeModule?.app ?? aeModule;

/**
 * return the currently active locale
 * @returns {string}
 */
export async function getLocale(): Promise<string> {
    const uxp = require("uxp");
    return uxp.host.uiLocale;
}