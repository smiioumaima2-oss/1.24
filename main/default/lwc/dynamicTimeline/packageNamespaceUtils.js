/**
 * Package namespace deduced at run time (rule 7): no namespace literal in the sources.
 * The prefix is read from the qualified API name of a field that the package itself ships
 * (imported through @salesforce/schema). Without a namespace (scratch org) the prefix is empty.
 */

/**
 * @param {*} apiName a field API name, or an object carrying fieldApiName, or "Object.Field"
 * @returns {string} the namespace prefix with its trailing double underscore, or ''
 */
export function namespacePrefixOf(apiName) {
  let name = apiName;
  if (name && typeof name === "object") {
    name = name.fieldApiName || name.objectApiName;
  }
  if (typeof name !== "string") {
    return "";
  }
  const local = name.includes(".") ? name.split(".").pop() : name,
    match = /^([A-Za-z][A-Za-z0-9]*)__[A-Za-z0-9_]+?__[A-Za-z]+$/.exec(local);
  return match ? `${match[1]}__` : "";
}

/**
 * @param {*} sample API name of a packaged field (see namespacePrefixOf)
 * @param {string} localName the name without namespace
 * @returns {string} the namespace-qualified name
 */
export function qualifyWithPackageNamespace(sample, localName) {
  return `${namespacePrefixOf(sample)}${localName}`;
}