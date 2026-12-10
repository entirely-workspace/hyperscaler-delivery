"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.NAME_LIMITS = void 0;
exports.cellPrefix = cellPrefix;
exports.flowLogPrefix = flowLogPrefix;
exports.workflowsStackName = workflowsStackName;
exports.functionsStackName = functionsStackName;
exports.functionTriggerRelayName = functionTriggerRelayName;
exports.functionTriggerRelayLogGroup = functionTriggerRelayLogGroup;
exports.functionScheduleGroupName = functionScheduleGroupName;
exports.cellBusName = cellBusName;
exports.cellAlarmTopicName = cellAlarmTopicName;
exports.functionConfigPath = functionConfigPath;
exports.functionHookSecretName = functionHookSecretName;
exports.portalFlowHookListPath = portalFlowHookListPath;
exports.cellSecretsPath = cellSecretsPath;
exports.secretConnectionName = secretConnectionName;
exports.secretConnectionPrefix = secretConnectionPrefix;
exports.cellSecretHostsPath = cellSecretHostsPath;
exports.portalFlowSecretsPath = portalFlowSecretsPath;
exports.functionHookSecretsPath = functionHookSecretsPath;
exports.functionLogPrefix = functionLogPrefix;
exports.portalFunctionListPath = portalFunctionListPath;
exports.portalDeployedFunctionListPath = portalDeployedFunctionListPath;
exports.deployedFunctionListPathOf = deployedFunctionListPathOf;
exports.cellName = cellName;
exports.workflowPrefixes = workflowPrefixes;
const crypto_1 = require("crypto");
function cellPrefix(project, tenant) {
    if (!/^[a-z0-9][a-z0-9-]*$/i.test(project))
        throw new Error(`a project id is letters, digits and hyphens, got ${JSON.stringify(project)}`);
    if (!/^[a-z][a-z0-9-]{0,31}$/.test(tenant))
        throw new Error(`a tenant id is lower case letters, digits and hyphens, got ${JSON.stringify(tenant)}`);
    const h6 = (0, crypto_1.createHash)('sha256').update(`${project}/${tenant}`).digest('hex').slice(0, 6);
    return `cs_${tenant}_${h6}_`;
}
function flowLogPrefix(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/flows/`;
}
function workflowsStackName(project, tenant) {
    return `${cellPrefix(project, tenant).replace(/_/g, '-')}workflows`;
}
function functionsStackName(project, tenant) {
    return `${cellPrefix(project, tenant).replace(/_/g, '-')}functions`;
}
function functionTriggerRelayName(tenant) {
    cellPrefix('p', tenant);
    return `censhare-${tenant}-function-triggers`;
}
function functionTriggerRelayLogGroup(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/function-triggers`;
}
function functionScheduleGroupName(project, tenant) {
    return `${cellPrefix(project, tenant)}functions`;
}
function cellBusName(tenant) {
    cellPrefix('p', tenant);
    return `censhare-${tenant}`;
}
function cellAlarmTopicName(tenant) {
    cellPrefix('p', tenant);
    return `censhare-${tenant}-alarms`;
}
function functionConfigPath(project, tenant, name) {
    cellPrefix(project, tenant);
    if (!/^[a-z][a-z0-9-]*$/.test(name))
        throw new Error(`a function name is lower case letters, digits and hyphens, got ${JSON.stringify(name)}`);
    return `/censhare/${project}/${tenant}/functions/${name}/`;
}
function functionHookSecretName(project, tenant, name) {
    if (!/^[a-z][a-z0-9-]*$/.test(name))
        throw new Error(`a function name is lower case letters, digits and hyphens, got ${JSON.stringify(name)}`);
    return `${functionHookSecretsPath(project, tenant)}${name}`;
}
function portalFlowHookListPath(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/portal/flow-hooks`;
}
function cellSecretsPath(project, tenant) {
    cellPrefix(project, tenant);
    return `censhare/${project}/${tenant}/secrets/`;
}
const CONNECTION_INFIX = 'secret-';
function secretConnectionName(prefix, name) {
    if (!/^[a-z][a-z0-9-]{1,39}$/.test(name))
        throw new Error(`a secret's name is 2-40 lower-case letters, digits or dashes, got ${JSON.stringify(name)}`);
    const full = `${prefix}${CONNECTION_INFIX}${name}`;
    if (full.length > exports.NAME_LIMITS.connection)
        throw new Error(`secret "${name}" is too long for a connection on this cell: at most ${exports.NAME_LIMITS.connection - prefix.length - CONNECTION_INFIX.length} characters`);
    return full;
}
function secretConnectionPrefix(project, tenant) {
    return `${cellPrefix(project, tenant)}${CONNECTION_INFIX}`;
}
function cellSecretHostsPath(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/secret-hosts`;
}
function portalFlowSecretsPath(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/portal/flow-secrets`;
}
function functionHookSecretsPath(project, tenant) {
    cellPrefix(project, tenant);
    return `censhare/${project}/${tenant}/hooks/`;
}
function functionLogPrefix(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/functions/`;
}
function portalFunctionListPath(project, tenant) {
    cellPrefix(project, tenant);
    return `/censhare/${project}/${tenant}/portal/functions`;
}
function portalDeployedFunctionListPath(project, tenant) {
    return deployedFunctionListPathOf(portalFunctionListPath(project, tenant));
}
function deployedFunctionListPathOf(listPath) {
    return `${listPath}-deployed`;
}
exports.NAME_LIMITS = { stateMachine: 80, queue: 80, rule: 64, role: 64, function: 64, table: 255, connection: 64 };
function cellName(prefix, name, kind) {
    if (!/^[a-z][a-z0-9-]*$/.test(name))
        throw new Error(`a name is lower case letters, digits and hyphens, got ${JSON.stringify(name)}`);
    const full = `${prefix}${name}`;
    if (full.length > exports.NAME_LIMITS[kind]) {
        throw new Error(`${full} has ${full.length} characters; a ${kind} name takes at most ${exports.NAME_LIMITS[kind]}`);
    }
    return full;
}
function workflowPrefixes(project, tenant) {
    return [cellPrefix(project, tenant)];
}
