<template>
    <div class="p-8">
        <h1 class="text-3xl font-bold mt-8">
            Deploy Function
        </h1>

        <div class="flex flex-row space-x-4 pt-6">
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                Function Description
            </div>
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                Create Function
            </div>
            <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
                Function Deployment
            </div>
        </div>

        <div class="grid grid-cols-1 lg:grid-cols-2 gap-8 mt-6">
            <div class="p-6 border border-gray-300 rounded-lg space-y-4">
                <div>
                    <label class="block font-semibold">Function Name <span class="text-red-500">*</span></label>
                    <div class="border text-gray-400 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ functionName || savedFunctionName }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold">Function Description <span class="text-red-500">*</span></label>
                    <div
                        class="border text-gray-400 border-gray-300 rounded-lg p-2 w-full bg-gray-100 whitespace-pre-wrap">
                        {{ description }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold text-sm text-gray-500">Access Management <span
                            class="text-red-500">*</span></label>
                    <div class="border text-gray-400 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ access }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold mt-4">Uploaded Function File <span
                            class="text-red-500">*</span></label>
                    <div class="border text-gray-400 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ uploadedFunctionName }}
                    </div>
                </div>

                <div>
                    <label class="block font-semibold mt-4">Uploaded Docker File <span
                            class="text-red-500">*</span></label>
                    <div class="border text-gray-400 border-gray-300 rounded-lg p-2 w-full bg-gray-100">
                        {{ uploadedDockerName }}
                    </div>
                </div>
            </div>

            <div class="p-6 border border-gray-300 rounded-lg">
                <h2 class="text-xl font-semibold text-gray-700 mb-2">Docker File Preview</h2>
                <div ref="editorContainer" class="border rounded-lg h-80 resize-y overflow-auto"></div>
            </div>
        </div>

        <div class="flex justify-end space-x-4 mt-8">
            <button @click="goBack"
                class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
                Back
            </button>
            <button :disabled="!canDeploy || loading" @click="confirmDeploy = true"
                class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg disabled:opacity-50 disabled:cursor-not-allowed">
                {{ loading ? "Deploying..." : "Deploy Function" }}
            </button>
        </div>

        <div v-if="errorMessage && !confirmDeploy" class="mt-4 rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ errorMessage }}
        </div>

        <div v-if="successMessage" class="mt-4 rounded-lg border border-green-200 bg-green-50 px-4 py-3 text-sm text-green-700">
            <div>{{ successMessage }}</div>
            <div v-if="deploymentId" class="mt-1 break-all text-xs text-green-800">
                Deployment ID: {{ deploymentId }}
            </div>
            <div v-if="deploymentStatus" class="mt-1 text-xs text-green-800">
                Status: {{ deploymentStatus }}
            </div>
        </div>

        <div v-if="confirmDeploy" class="fixed inset-0 bg-black bg-opacity-40 flex items-center justify-center z-50">
            <div class="bg-white rounded-lg p-8 max-w-md w-full shadow-lg">
                <h2 class="text-xl font-bold mb-4">Confirm Deployment</h2>

                <p class="mb-6">
                    Are you sure you want to deploy this function?
                </p>

                <div v-if="errorMessage" class="mb-4 rounded-lg bg-red-100 px-4 py-3 text-sm text-red-700">
                    {{ errorMessage }}
                </div>

                <div class="flex justify-end space-x-4">
                    <button @click="confirmDeploy = false" :disabled="loading"
                        class="px-4 py-2 bg-gray-200 text-gray-700 rounded-lg hover:bg-gray-300 disabled:opacity-50">
                        No
                    </button>

                    <button @click="deployFunction" :disabled="loading"
                        class="px-4 py-2 bg-[#42489E] text-white rounded-lg hover:bg-cyan-700 disabled:opacity-50">
                        {{ loading ? "Deploying..." : "Yes" }}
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
import {
    useApiV1BaseUrl,
    useDeploymentApiV1BaseUrl,
} from "~/composables/useApiBaseUrl";
import {
    extractRequestErrorMessage,
    getStoredFunctionRecord,
    startFunctionDeployment,
} from "~/utils/functionDeployment";

export default {
    name: "FuncStepFour",
    emits: ["goBack"],
    data() {
        return {
            savedFunctionName: globalThis.localStorage?.getItem("funcName") || "",
            functionName: globalThis.localStorage?.getItem("funcName") || "",
            description: globalThis.localStorage?.getItem("funcDescription") || "",
            access: globalThis.localStorage?.getItem("access") || "private",
            uploadedFunctionName: globalThis.localStorage?.getItem("uploadedFunctionName") || "",
            uploadedDockerName: globalThis.localStorage?.getItem("uploadedDockerName") || "",
            uploadedFunctionContent: globalThis.localStorage?.getItem("uploadedFunctionContent") || "",
            uploadedDockerContent: globalThis.localStorage?.getItem("uploadedDockerContent") || "",
            editorView: null,
            confirmDeploy: false,
            errorMessage: "",
            successMessage: "",
            loading: false,
            deploymentId: "",
            deploymentStatus: "",
        };
    },
    mounted() {
        this.editorView = new EditorView({
            state: EditorState.create({
                doc: this.uploadedDockerContent,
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
    beforeUnmount() {
        if (this._deployPollTimer) {
            clearInterval(this._deployPollTimer);
            this._deployPollTimer = null;
        }
    },
    computed: {
        canDeploy() {
            return (
                this.functionName &&
                this.description &&
                this.access &&
                this.uploadedFunctionName &&
                this.uploadedDockerName
            );
        },
    },
    methods: {
        goBack() {
            this.$emit("goBack");
        },
        async deployFunction() {
            this.errorMessage = "";
            this.successMessage = "";
            this.deploymentId = "";
            this.deploymentStatus = "";

            const idToken = globalThis.localStorage?.getItem("idToken");
            const preferredProvider = globalThis.localStorage?.getItem("integration") || "";
            const triggerType = globalThis.localStorage?.getItem("triggerType") || "public";
            const runtime = globalThis.localStorage?.getItem("runtime") || "dart";
            const uploadedPubspecContent =
                globalThis.localStorage?.getItem("uploadedYamlContent") || "";

            let projectData = null;
            try {
                projectData = JSON.parse(
                    globalThis.localStorage?.getItem("project_created") || "null"
                );
            } catch {
                projectData = null;
            }

            const projectId =
                projectData?.id || projectData?.uid || projectData?.project_id || "";

            if (!idToken) {
                this.errorMessage = "Please login before deploying a function.";
                return;
            }

            if (!projectId) {
                this.errorMessage =
                    "No active project found. Please create or select a project first.";
                return;
            }

            if (!this.functionName?.trim()) {
                this.errorMessage = "Please enter a function name.";
                return;
            }

            if (!this.uploadedFunctionContent?.trim()) {
                this.errorMessage = "Please add a Dart function file before deploying.";
                return;
            }

            if (!this.uploadedDockerContent?.trim()) {
                this.errorMessage = "Please add a Dockerfile before deploying.";
                return;
            }

            this.loading = true;

            try {
                const existingFunction = getStoredFunctionRecord(projectId);
                const result = await startFunctionDeployment({
                    apiBaseUrl: useApiV1BaseUrl(),
                    deploymentApiBaseUrl: useDeploymentApiV1BaseUrl(),
                    idToken,
                    projectId,
                    existingFunctionId: existingFunction?.id,
                    functionName: this.functionName.trim(),
                    description: this.description?.trim() || "My function description",
                    access: this.access,
                    triggerType,
                    runtime,
                    uploadedFunctionContent: this.uploadedFunctionContent,
                    uploadedDockerContent: this.uploadedDockerContent,
                    pubspecYaml: uploadedPubspecContent,
                    preferredProvider,
                });

                globalThis.localStorage?.setItem(
                    "function_created",
                    JSON.stringify(result.functionRecord)
                );
                globalThis.localStorage?.setItem(
                    "deployment_created",
                    JSON.stringify({
                        deploymentId: result.deployment?.deploymentId || "",
                        status: result.deployment?.status || "queued",
                        provider: result.provider,
                        functionId: result.functionRecord.id,
                        projectId,
                        requestedAt: new Date().toISOString(),
                    })
                );

                this.deploymentId = result.deployment?.deploymentId || "";
                this.deploymentStatus = result.deployment?.status || "queued";
                this.successMessage = `Deployment queued for ${result.provider.toUpperCase()}.`;
                this.confirmDeploy = false;
            } catch (error) {
                globalThis.console?.error("Error deploying function:", error);
                this.errorMessage = extractRequestErrorMessage(
                    error,
                    "Failed to deploy function."
                );
            } finally {
                this.loading = false;
            }
        },
    },
};
</script>

<style scoped>
.codemirror {
    font-family: monospace;
    height: 100%;
}

@media (max-width: 768px) {
    .grid-cols-1.lg\:grid-cols-2 {
        grid-template-columns: 1fr !important;
    }
}
</style>
