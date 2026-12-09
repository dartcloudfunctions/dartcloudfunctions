<template>
    <div>
        <h1 class="text-3xl font-bold">Review & Deploy</h1>
        <p class="text-gray-400 pt-2">
            Confirm the function details and artifacts before creating or deploying.
        </p>

        <div class="flex flex-wrap gap-3 pt-6">
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                Details
            </div>
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                Code
            </div>
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                Dockerfile
            </div>
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                pubspec.yaml
            </div>
            <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
                Review & Deploy
            </div>
        </div>

        <div class="grid grid-cols-1 lg:grid-cols-2 gap-8 mt-8">
            <div class="p-6 border border-gray-300 rounded-lg space-y-4">
                <div>
                    <label class="block font-semibold">Function Name <span class="text-red-500">*</span></label>
                    <div class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ functionName || '-' }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold">Function Description <span class="text-red-500">*</span></label>
                    <div
                        class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100 whitespace-pre-wrap">
                        {{ description || '-' }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold">Trigger Type <span class="text-red-500">*</span></label>
                    <div class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ triggerType || 'public' }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold mt-4">Function Code <span class="text-red-500">*</span></label>
                    <div class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ uploadedFunctionName || 'main.dart' }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold mt-4">Dockerfile <span class="text-red-500">*</span></label>
                    <div class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ uploadedDockerName || 'Dockerfile' }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold mt-4">pubspec.yaml <span class="text-red-500">*</span></label>
                    <div class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ uploadedYamlName || 'pubspec.yaml' }}
                    </div>
                </div>
                <div>
                    <label class="block font-semibold">Provider</label>
                    <div class="border text-gray-700 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ provider || '-' }}
                    </div>
                </div>
            </div>

            <div class="p-6 border border-gray-300 rounded-lg min-w-0">
                <div class="flex flex-wrap justify-between items-center gap-3 mb-2">
                    <h2 class="text-xl font-semibold text-gray-700">File Preview</h2>

                    <div class="flex flex-wrap gap-2">
                        <button @click="setPreview('code')"
                            :class="preview === 'code' ? 'bg-[#42489E] text-white' : 'bg-gray-200 text-gray-700'"
                            class="px-3 py-1 rounded-lg text-sm font-semibold">
                            Code
                        </button>
                        <button @click="setPreview('docker')"
                            :class="preview === 'docker' ? 'bg-[#42489E] text-white' : 'bg-gray-200 text-gray-700'"
                            class="px-3 py-1 rounded-lg text-sm font-semibold">
                            Docker
                        </button>
                        <button @click="setPreview('yaml')"
                            :class="preview === 'yaml' ? 'bg-[#42489E] text-white' : 'bg-gray-200 text-gray-700'"
                            class="px-3 py-1 rounded-lg text-sm font-semibold">
                            YAML
                        </button>
                    </div>
                </div>

                <div ref="editorContainer" class="border rounded-lg h-80 resize-y overflow-auto"></div>
            </div>
        </div>

        <p v-if="errorMessage" class="mt-4 whitespace-pre-wrap break-words text-sm text-red-600">
            {{ errorMessage }}
        </p>

        <p v-if="deploymentStatus" class="mt-4 text-sm text-gray-700">
            Status: <span class="font-semibold text-[#42489E]">{{ deploymentStatus }}</span>
        </p>
        <p v-if="deploymentStatusMessage" class="mt-2 text-sm text-amber-700">
            {{ deploymentStatusMessage }}
        </p>

        <div class="flex flex-wrap justify-end gap-4 mt-8">
            <button @click="goBack"
                class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
                Back
            </button>
            <button :disabled="!canCreate || creating || loading" @click="createFunctionOnly"
                class="px-6 py-3 bg-gray-700 hover:bg-gray-800 text-white font-semibold rounded-lg disabled:opacity-50 disabled:cursor-not-allowed">
                {{ creating ? 'Creating...' : isEditMode ? 'Update Draft' : 'Create Draft' }}
            </button>
            <button :disabled="!canDeploy || creating || loading" @click="confirmDeploy = true"
                class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg disabled:opacity-50 disabled:cursor-not-allowed">
                {{ loading ? 'Deploying...' : 'Deploy Function' }}
            </button>
            <button @click="goToFunctions"
                class="px-4 py-2 bg-[#42489E] text-white rounded-lg hover:bg-indigo-700 font-semibold">
                Back to Functions
            </button>
        </div>

        <div v-if="confirmDeploy" class="fixed inset-0 bg-black bg-opacity-40 flex items-center justify-center z-50">
            <div class="bg-white rounded-lg p-8 max-w-md w-full shadow-lg">
                <h2 class="text-xl font-bold mb-4">Confirm Deployment</h2>
                <p class="mb-6">
                    This will create a draft if one does not exist, then start deployment with the selected project
                    provider.
                </p>
                <p v-if="errorMessage" class="mb-4 whitespace-pre-wrap break-words text-sm text-red-600">{{ errorMessage }}</p>
                <div class="flex justify-end space-x-4">
                    <button @click="confirmDeploy = false"
                        class="px-4 py-2 bg-gray-200 text-gray-700 rounded-lg hover:bg-gray-300">
                        Cancel
                    </button>
                    <button :disabled="loading" @click="deployFunction"
                        class="px-4 py-2 bg-[#42489E] text-white rounded-lg hover:bg-cyan-700 disabled:opacity-50">
                        {{ loading ? 'Working...' : 'Deploy' }}
                    </button>
                </div>
            </div>
        </div>
    </div>
</template>

<script>
import { EditorState } from "@codemirror/state";
import { EditorView, keymap, highlightActiveLine } from "@codemirror/view";
import { defaultKeymap } from "@codemirror/commands";
import { oneDark } from "@codemirror/theme-one-dark";
import axios from "axios";
import {
    useApiV1BaseUrl,
    useDeploymentApiV1BaseUrl,
} from "~/composables/useApiBaseUrl";
import { useFunctionBuilder } from "~/composables/useFunctionBuilder";
import {
    buildGeneratedDockerfile,
    buildGeneratedPubspecYaml,
    normalizeFunctionAccessMode,
    resolveRuntimeVersion,
    saveFunctionArtifactFiles,
} from "~/utils/functionDeployment";
import {
    createDeploymentProgressKey,
    getDeploymentFailureMessage,
    getDeploymentEventType,
    getDeploymentMonitoringMessage,
    getDeploymentPollingDelayMs,
    getLatestDeploymentEvent,
    hasDeploymentMonitoringTimedOut,
    isDeploymentTerminalEventType,
    isDeploymentTerminalStatus,
} from "~/utils/deploymentMonitoring";
import {
    buildGcpDeploymentTarget,
    isCompleteGcpDeploymentConfig,
    normalizeGcpDeploymentConfig,
} from "~/utils/gcpDeploymentConfig";
import {
    buildAwsDeploymentTarget,
    isCompleteAwsDeploymentConfig,
    normalizeAwsDeploymentConfig,
} from "~/utils/awsDeploymentConfig";
import { canUseGkeRuntimeForCurrentPlan } from "~/utils/providerEntitlements";

const builder = useFunctionBuilder();

export default {
    name: "FuncStepFive",
    emits: ["goBack", "goBackToFunctions"],
    data() {
        return {
            isEditMode: localStorage.getItem("edit_mode") === "true",
            editFunction: JSON.parse(localStorage.getItem("edit_function") || "null"),
            functionName: builder.name || localStorage.getItem("funcName") || "",
            description:
                builder.description ??
                localStorage.getItem("funcDescription") ??
                "",
            access: localStorage.getItem("access") || "private",
            triggerType: builder.triggerType || localStorage.getItem("triggerType") || "public",
            runtime: resolveRuntimeVersion(builder.runtime || localStorage.getItem("runtimeVersion") || ""),
            uploadedFunctionName: localStorage.getItem("uploadedFunctionName") || "main.dart",
            uploadedDockerName: localStorage.getItem("uploadedDockerName") || "Dockerfile",
            uploadedYamlName: localStorage.getItem("uploadedYamlName") || "pubspec.yaml",
            uploadedFunctionContent: builder.code || localStorage.getItem("uploadedFunctionContent") || "",
            uploadedDockerContent:
                builder.docker ||
                localStorage.getItem("uploadedDockerContent") ||
                buildGeneratedDockerfile(
                    builder.runtime || localStorage.getItem("runtimeVersion") || "",
                    localStorage.getItem("uploadedFunctionName") || "main.dart"
                ),
            uploadedYamlContent:
                builder.yaml ||
                localStorage.getItem("uploadedYamlContent") ||
                buildGeneratedPubspecYaml(
                    builder.name || localStorage.getItem("funcName") || "my_function",
                    builder.runtime || localStorage.getItem("runtimeVersion") || ""
                ),
            preview: "code",
            editorView: null,
            confirmDeploy: false,
            loading: false,
            creating: false,
            errorMessage: "",
            deploymentStatus: "",
            deploymentStatusMessage: "",
            deploymentEvents: [],
            provider: localStorage.getItem("selectedProvider") || "",
            gcpTarget: {
                region: "",
                artifactRepository: "",
                namespace: "default",
                containerName: "",
            },
            awsTarget: {
                bucketName: "",
                region: "",
                roleArn: "",
                codebuildProject: "",
                ecrRepositoryUri: "",
                lambdaExecutionRoleArn: "",
            },
            azureConfig: JSON.parse(localStorage.getItem("azureConfig") || "{}"),
        };
    },
    computed: {
        canCreate() {
            return Boolean(this.functionName.trim() && this.description.trim() && this.triggerType);
        },
        canDeploy() {
            return Boolean(
                this.canCreate &&
                this.uploadedFunctionContent.trim() &&
                this.uploadedDockerContent.trim() &&
                this.uploadedYamlContent.trim()
            );
        },
    },
    mounted() {
        this.persistSnapshot();
        this.initEditor(this.getPreviewContent());
        if (this.provider.toLowerCase() === "gcp") {
            this.loadGcpDeploymentConfig();
        } else if (this.provider.toLowerCase() === "aws") {
            this.loadAwsDeploymentConfig();
        }
    },
    beforeUnmount() {
        if (this._deployPollTimer) {
            clearTimeout(this._deployPollTimer);
            this._deployPollTimer = null;
        }
        if (this.editorView) {
            this.editorView.destroy();
            this.editorView = null;
        }
    },
    methods: {
        persistSnapshot() {
            const accessMode = normalizeFunctionAccessMode(this.access, this.triggerType);
            this.access = accessMode;
            this.triggerType = accessMode;
            builder.name = this.functionName;
            builder.description = this.description;
            builder.triggerType = accessMode;
            builder.code = this.uploadedFunctionContent;
            builder.docker = this.uploadedDockerContent;
            builder.yaml = this.uploadedYamlContent;

            localStorage.setItem("funcName", this.functionName);
            localStorage.setItem("funcDescription", this.description);
            localStorage.setItem("triggerType", accessMode);
            localStorage.setItem("access", accessMode);
            localStorage.setItem("uploadedFunctionContent", this.uploadedFunctionContent);
            localStorage.setItem("uploadedDockerContent", this.uploadedDockerContent);
            localStorage.setItem("uploadedYamlContent", this.uploadedYamlContent);
            localStorage.setItem("uploadedFunctionName", this.uploadedFunctionName);
            localStorage.setItem("uploadedDockerName", this.uploadedDockerName);
            localStorage.setItem("uploadedYamlName", this.uploadedYamlName);

            const currentFunctionId = this.editFunction?.id || builder.createdFunction?.id;
            if (currentFunctionId) {
                saveFunctionArtifactFiles(currentFunctionId, {
                    code: this.uploadedFunctionContent,
                    docker: this.uploadedDockerContent,
                    yaml: this.uploadedYamlContent,
                    names: {
                        code: this.uploadedFunctionName,
                        docker: this.uploadedDockerName,
                        yaml: this.uploadedYamlName,
                    },
                });
            }
        },
        getPreviewContent() {
            if (this.preview === "code") return this.uploadedFunctionContent;
            if (this.preview === "docker") return this.uploadedDockerContent;
            return this.uploadedYamlContent;
        },
        setPreview(type) {
            this.preview = type;
            this.updateEditor(this.getPreviewContent());
        },
        initEditor(content) {
            if (!this.$refs.editorContainer || this.editorView) return;

            this.editorView = new EditorView({
                state: EditorState.create({
                    doc: content,
                    extensions: [
                        keymap.of(defaultKeymap),
                        highlightActiveLine(),
                        oneDark,
                        EditorView.editable.of(false),
                    ],
                }),
                parent: this.$refs.editorContainer,
            });
        },
        updateEditor(content) {
            if (!this.editorView) return;

            this.editorView.dispatch({
                changes: {
                    from: 0,
                    to: this.editorView.state.doc.length,
                    insert: content,
                },
            });
        },
        goBack() {
            this.$emit("goBack");
        },
        validateBeforeCreate() {
            if (!this.functionName.trim()) return "Function name is required.";
            if (!this.description.trim()) return "Function description is required.";
            if (!this.triggerType) return "Trigger type is required.";
            return "";
        },
        validateBeforeDeploy() {
            const createError = this.validateBeforeCreate();
            if (createError) return createError;
            if (!this.uploadedFunctionContent.trim()) return "Function code is required.";
            if (!this.uploadedDockerContent.trim()) return "Dockerfile is required.";
            if (!this.uploadedDockerContent.trim().startsWith("FROM")) return "Dockerfile must start with FROM.";
            if (!this.uploadedYamlContent.trim()) return "pubspec.yaml is required.";
            if (!this.uploadedYamlContent.includes("environment:") || !this.uploadedYamlContent.includes("sdk:")) {
                return "Invalid pubspec.yaml: missing environment or sdk.";
            }

            if (!this.provider) return "Provider is required.";

            // GCP validation
            if (this.provider.toLowerCase() === "gcp") {
                const {
                    region,
                    artifactRepository,
                    namespace,
                    bucketName,
                    runtimeTarget,
                } = normalizeGcpDeploymentConfig(this.gcpTarget, {
                    allowGke: canUseGkeRuntimeForCurrentPlan(),
                });

                if (!region || !artifactRepository || !bucketName) {
                    return "Missing required GCP deployment configuration. Configure the GCS bucket, region, and Artifact Registry repository in Integrations.";
                }
                if (!runtimeTarget) {
                    return "Missing GCP runtime target. Configure Cloud Run or GKE in Integrations.";
                }
                if (runtimeTarget === "gke" && !canUseGkeRuntimeForCurrentPlan()) {
                    return "GKE runtime target is not available for the current subscription plan.";
                }
                if (runtimeTarget === "gke" && !namespace) {
                    return "Missing GKE namespace. Configure the GCP GKE target in Integrations.";
                }
            }

            if (this.provider.toLowerCase() === "aws") {
                const {
                    bucketName,
                    region,
                    roleArn,
                    codebuildProject,
                    ecrRepositoryUri,
                    lambdaExecutionRoleArn,
                } = normalizeAwsDeploymentConfig(this.awsTarget);

                if (!bucketName || !region || !roleArn || !codebuildProject || !ecrRepositoryUri || !lambdaExecutionRoleArn) {
                    return "Missing required AWS deployment configuration. Configure the S3 bucket, region, IAM role, CodeBuild project, ECR repository, and Lambda execution role in Integrations.";
                }
            }

            // Azure validation (optional but good)
            // if (this.provider === "azure") {
            //     const { resourceGroup, appName, repository } = this.azureConfig || {};
            //     if (!resourceGroup || !appName || !repository) {
            //         return "Missing required Azure configuration fields.";
            //     }
            // }
            return "";
        },
        getStoredFunction() {
            return builder.createdFunction || JSON.parse(localStorage.getItem("function_created") || "null");
        },
        async loadGcpDeploymentConfig({ reportErrors = false } = {}) {
            const idToken = localStorage.getItem("idToken");
            const projectData = JSON.parse(localStorage.getItem("project_created") || "null");

            if (!idToken || !projectData?.id) {
                if (reportErrors) {
                    this.errorMessage = !idToken
                        ? "Please log in before deploying a function."
                        : "No active project found. Please create or select a project first.";
                }
                return false;
            }

            try {
                const base = useDeploymentApiV1BaseUrl();
                const response = await axios.get(
                    `${base}/projects/${projectData.id}/integrations/gcp/bucket/config`,
                    {
                        headers: {
                            Authorization: `Bearer ${idToken}`,
                        },
                    }
                );
                const config = normalizeGcpDeploymentConfig(response.data || {}, {
                    allowGke: canUseGkeRuntimeForCurrentPlan(),
                });
                this.gcpTarget = config;
                this.gcpConfigLoaded = true;

                if (!isCompleteGcpDeploymentConfig(config, {
                    allowGke: canUseGkeRuntimeForCurrentPlan(),
                })) {
                    if (reportErrors) {
                        this.errorMessage = "GCP deployment configuration is incomplete. Configure the GCS bucket, region, Artifact Registry repository, and runtime target in Integrations.";
                    }
                    return false;
                }

                return true;
            } catch (error) {
                if (reportErrors) {
                    this.errorMessage =
                        error.response?.data?.error?.message ||
                        error.response?.data?.message ||
                        error.message ||
                        "Failed to load GCP deployment configuration.";
                }
                return false;
            }
        },
        async loadAwsDeploymentConfig({ reportErrors = false } = {}) {
            const idToken = localStorage.getItem("idToken");
            const projectData = JSON.parse(localStorage.getItem("project_created") || "null");

            if (!idToken || !projectData?.id) {
                if (reportErrors) {
                    this.errorMessage = !idToken
                        ? "Please log in before deploying a function."
                        : "No active project found. Please create or select a project first.";
                }
                return false;
            }

            try {
                const base = useDeploymentApiV1BaseUrl();
                const response = await axios.get(
                    `${base}/projects/${projectData.id}/integrations/aws/config`,
                    {
                        headers: {
                            Authorization: `Bearer ${idToken}`,
                        },
                    }
                );
                const config = normalizeAwsDeploymentConfig(response.data || {});
                this.awsTarget = config;

                if (!isCompleteAwsDeploymentConfig(config)) {
                    if (reportErrors) {
                        this.errorMessage = "AWS deployment configuration is incomplete. Configure the S3 bucket, region, IAM role, CodeBuild project, ECR repository, and Lambda execution role in Integrations.";
                    }
                    return false;
                }

                return true;
            } catch (error) {
                if (reportErrors) {
                    this.errorMessage =
                        error.response?.data?.error?.message ||
                        error.response?.data?.message ||
                        error.message ||
                        "Failed to load AWS deployment configuration.";
                }
                return false;
            }
        },
        async createFunctionOnly() {
            return this.createOrUpdateFunction({ showDraftStatus: true });
        },
        async createOrUpdateFunction({ showDraftStatus = false, apiBaseUrl } = {}) {
            if (this.creating) return null;

            const validationError = this.validateBeforeCreate();
            if (validationError) {
                this.errorMessage = validationError;
                return null;
            }

            const idToken = localStorage.getItem("idToken");
            const projectData = JSON.parse(localStorage.getItem("project_created") || "null");

            this.errorMessage = "";

            if (!idToken) {
                this.errorMessage = "Please log in first.";
                return null;
            }

            if (!projectData?.id) {
                this.errorMessage = "No project selected.";
                return null;
            }

            this.creating = true;
            const base = apiBaseUrl || useApiV1BaseUrl();
            const accessMode = normalizeFunctionAccessMode(this.access, this.triggerType);

            try {
                if (this.isEditMode && this.editFunction?.id) {
                    await axios.put(
                        `${base}/functions/update`,
                        {
                            id: String(this.editFunction?.id || ""),
                            name: String(this.functionName || "").trim(),
                            description: String(this.description || ""),
                            access_management: accessMode,
                            trigger_type: accessMode,
                            runtime: this.runtime,
                        },
                        {
                            headers: {
                                Authorization: `Bearer ${idToken}`,
                                "Content-Type": "application/json",
                            },
                        }
                    );

                    const updated = {
                        ...this.editFunction,
                        id: this.editFunction.id,
                        name: String(this.functionName || "").trim(),
                        description: String(this.description || ""),
                        access_management: accessMode,
                        trigger_type: accessMode,
                        runtime: this.runtime,
                    };
                    builder.createdFunction = updated;
                    localStorage.setItem("function_created", JSON.stringify(updated));
                    saveFunctionArtifactFiles(updated.id, {
                        code: this.uploadedFunctionContent,
                        docker: this.uploadedDockerContent,
                        yaml: this.uploadedYamlContent,
                        names: {
                            code: this.uploadedFunctionName,
                            docker: this.uploadedDockerName,
                            yaml: this.uploadedYamlName,
                        },
                    });
                    localStorage.removeItem("edit_mode");
                    localStorage.removeItem("edit_function");
                    this.deploymentStatus = showDraftStatus ? "Function updated successfully." : this.deploymentStatus;
                    return updated;
                }

                const existing = this.getStoredFunction();
                if (existing?.id) return existing;

                const res = await axios.post(
                    `${base}/functions`,
                    {
                        project_id: projectData.id,
                        name: this.functionName.trim(),
                        description: this.description || "",
                        access_management: accessMode,
                        trigger_type: accessMode,
                        runtime: this.runtime,
                    },
                    {
                        headers: {
                            Authorization: `Bearer ${idToken}`,
                            "Content-Type": "application/json",
                        },
                    }
                );

                const created = res.data?.data;
                if (!created?.id) {
                    throw new Error("Create function response did not include a function id.");
                }

                builder.createdFunction = created;
                localStorage.setItem("function_created", JSON.stringify(created));
                saveFunctionArtifactFiles(created.id, {
                    code: this.uploadedFunctionContent,
                    docker: this.uploadedDockerContent,
                    yaml: this.uploadedYamlContent,
                    names: {
                        code: this.uploadedFunctionName,
                        docker: this.uploadedDockerName,
                        yaml: this.uploadedYamlName,
                    },
                });
                this.deploymentStatus = showDraftStatus ? "Function created successfully as a draft." : this.deploymentStatus;
                return created;
            } catch (err) {
                const apiError = err.response?.data?.error;

                if (apiError?.code === "FUNCTION_LIMIT_REACHED") {
                    this.errorMessage = "You have reached the maximum number of functions allowed in this plan.";
                } else {
                    this.errorMessage =
                        apiError?.message ||
                        err.response?.data?.message ||
                        err.message ||
                        "Something went wrong.";
                }
                return null;
            } finally {
                this.creating = false;
            }
        },
        async deployFunction() {
            if (this.loading) return;

            if (this.provider.toLowerCase() === "gcp") {
                const loaded = await this.loadGcpDeploymentConfig({ reportErrors: true });
                if (!loaded) {
                    this.confirmDeploy = false;
                    return;
                }
            } else if (this.provider.toLowerCase() === "aws") {
                const loaded = await this.loadAwsDeploymentConfig({ reportErrors: true });
                if (!loaded) {
                    this.confirmDeploy = false;
                    return;
                }
            }

            const validationError = this.validateBeforeDeploy();
            if (validationError) {
                this.errorMessage = validationError;
                this.confirmDeploy = false;
                return;
            }

            const idToken = localStorage.getItem("idToken");
            const projectData = JSON.parse(localStorage.getItem("project_created") || "null");

            this.errorMessage = "";

            if (!idToken) {
                this.errorMessage = "Please log in before deploying a function.";
                this.confirmDeploy = false;
                return;
            }

            if (!projectData?.id) {
                this.errorMessage = "No active project found. Please create or select a project first.";
                this.confirmDeploy = false;
                return;
            }

            this.persistSnapshot();
            this.loading = true;

            try {
                const deploymentBase = useDeploymentApiV1BaseUrl();
                const functionRecord = await this.createOrUpdateFunction({
                    apiBaseUrl: deploymentBase,
                });
                if (!functionRecord?.id) {
                    throw new Error(this.errorMessage || "Create function failed.");
                }

                const provider = this.provider.toLowerCase();

                if (!provider) {
                    throw new Error("Please select a provider before deploying.");
                }
                const clientRequestId = `deploy-${Date.now()}-${functionRecord.id}`;
                const base = deploymentBase;
                const accessMode = normalizeFunctionAccessMode(this.access, this.triggerType);

                const body = {
                    projectId: projectData.id,
                    functionId: functionRecord.id,
                    provider,
                    clientRequestId,
                    accessMode,
                    metadata: {
                        accessMode,
                        access_management: accessMode,
                        triggerType: accessMode,
                        trigger_type: accessMode,
                        runtimeVersion: this.runtime,
                        runtime_version: this.runtime,
                    },
                    artifactFiles: {
                        code_file: this.uploadedFunctionContent.trim(),
                        docker_file: this.uploadedDockerContent.trim(),
                        pubspec_yaml: this.uploadedYamlContent.trim(),
                    },
                };

                if (provider === "gcp") {
                    const gcpTarget = buildGcpDeploymentTarget(this.gcpTarget, functionRecord.id, {
                        allowGke: canUseGkeRuntimeForCurrentPlan(),
                    });
                    gcpTarget.accessMode = accessMode;
                    gcpTarget.allowUnauthenticated = accessMode === "public";
                    body.hostingModel = gcpTarget.runtimeTarget;
                    body.target = gcpTarget;
                }

                if (provider === "aws") {
                    body.target = buildAwsDeploymentTarget(this.awsTarget);
                }

                if (provider === "azure") {
                    body.azureConfig = this.azureConfig;
                }

                console.log("FINAL DEPLOY BODY:", JSON.stringify(body, null, 2));
                const deployRes = await axios.post(
                    `${base}/projects/${projectData.id}/deployments`,
                    body,

                    {
                        headers: {
                            Authorization: `Bearer ${idToken}`,
                            "Content-Type": "application/json",
                        },
                        validateStatus: (s) => (s >= 200 && s < 300) || s === 409,
                    }
                );

                if (deployRes.status === 409) {
                    throw new Error(
                        deployRes.data?.message ||
                        "A deployment with this request already exists."
                    );
                }

                const deploymentId = deployRes.data?.deploymentId;
                if (!deploymentId) {
                    throw new Error("Deployment response did not include deploymentId.");
                }

                saveFunctionArtifactFiles(functionRecord.id, {
                    code: this.uploadedFunctionContent.trim(),
                    docker: this.uploadedDockerContent.trim(),
                    yaml: this.uploadedYamlContent.trim(),
                    names: {
                        code: this.uploadedFunctionName,
                        docker: this.uploadedDockerName,
                        yaml: this.uploadedYamlName,
                    },
                });

                this.confirmDeploy = false;
                this.deploymentStatus = deployRes.data?.status || "queued";
                this.startDeploymentPoll(projectData.id, deploymentId, idToken);
            } catch (error) {
                this.confirmDeploy = false;
                this.errorMessage =
                    error.response?.data?.error?.message ||
                    error.response?.data?.message ||
                    error.message ||
                    "Failed to create or deploy function.";
            } finally {
                this.loading = false;
            }
        },
        async getConnectedProvider(projectId, idToken) {
            const base = useDeploymentApiV1BaseUrl();

            const res = await axios.get(
                `${base}/projects/${projectId}/integrations`,
                {
                    headers: {
                        Authorization: `Bearer ${idToken}`,
                    },
                }
            );

            const integrations = res.data?.integrations || [];
            const connected = integrations.find((integration) => integration.status === "connected");

            if (!connected) {
                throw new Error("No connected cloud provider found. Connect one in Integrations before deploying.");
            }

            return connected.provider.toLowerCase();
        },
        startDeploymentPoll(projectId, deploymentUuid, idToken) {
            if (this._deployPollTimer) {
                clearTimeout(this._deployPollTimer);
                this._deployPollTimer = null;
            }

            const base = useDeploymentApiV1BaseUrl();
            const headers = { Authorization: `Bearer ${idToken}` };
            const startedAt = Date.now();
            let lastProgressAt = startedAt;
            let lastProgressKey = "";

            const tick = async () => {
                try {
                    const [statusRes, eventsRes] = await Promise.all([
                        axios.get(`${base}/projects/${projectId}/deployments/${deploymentUuid}`, { headers }),
                        axios.get(`${base}/projects/${projectId}/deployments/${deploymentUuid}/events?limit=100`, { headers })
                            .catch((err) => {
                                console.warn("Deployment events polling skipped:", err);
                                return { data: { events: [] } };
                            }),
                    ]);
                    const status = statusRes.data?.deployment?.status ?? "";
                    this.deploymentStatus = status;
                    this.deploymentEvents = eventsRes.data?.events ?? [];

                    const latestEvent = getLatestDeploymentEvent(this.deploymentEvents);
                    const progressKey = createDeploymentProgressKey({
                        status,
                        events: this.deploymentEvents,
                    });
                    const now = Date.now();
                    const elapsedMs = now - startedAt;

                    if (progressKey !== lastProgressKey) {
                        lastProgressKey = progressKey;
                        lastProgressAt = now;
                    }

                    if (
                        isDeploymentTerminalStatus(status) ||
                        isDeploymentTerminalEventType(getDeploymentEventType(latestEvent))
                    ) {
                        this.deploymentStatusMessage = "";
                        const failureMessage = getDeploymentFailureMessage({
                            deployment: statusRes.data?.deployment,
                            events: this.deploymentEvents,
                        });
                        if (failureMessage) {
                            this.errorMessage = failureMessage;
                        }
                        clearTimeout(this._deployPollTimer);
                        this._deployPollTimer = null;
                        return;
                    }

                    const timedOut = hasDeploymentMonitoringTimedOut({ elapsedMs });
                    this.deploymentStatusMessage = getDeploymentMonitoringMessage({
                        elapsedMs,
                        idleMs: now - lastProgressAt,
                        timedOut,
                    });

                    if (timedOut) {
                        this.deploymentStatus = "monitoring_timed_out";
                        this._deployPollTimer = null;
                        return;
                    }

                    this._deployPollTimer = setTimeout(
                        tick,
                        getDeploymentPollingDelayMs({ elapsedMs })
                    );
                } catch (e) {
                    clearTimeout(this._deployPollTimer);
                    this._deployPollTimer = null;
                    this.errorMessage =
                        e.response?.data?.error?.message ||
                        e.message ||
                        "Deployment status poll failed.";
                }
            };

            tick();
        },
        goToFunctions() {
            this.$emit("goBackToFunctions");
        },
    },
};
</script>

<style scoped>
.cm-editor {
    height: 100%;
}

@media (max-width: 768px) {
    .grid-cols-1.lg\:grid-cols-2 {
        grid-template-columns: 1fr !important;
    }
}
</style>
