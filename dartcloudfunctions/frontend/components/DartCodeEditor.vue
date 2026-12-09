<template>
    <div class="editor-wrapper">
        <div ref="editorRef" class="editor"></div>
        <button @click="sendToBackend" class="mt-2 px-4 py-2 bg-blue-600 text-white rounded">
            Send to Backend
        </button>
    </div>
</template>

<script setup>
import { ref, onMounted, watch } from 'vue'
import { EditorState } from '@codemirror/state'
import { EditorView, keymap } from '@codemirror/view'
import { defaultKeymap } from '@codemirror/commands'
import { lintGutter } from '@codemirror/lint'
import { oneDark } from '@codemirror/theme-one-dark'

//  Import Dart Support
import { StreamLanguage } from '@codemirror/language'
import { dart } from '@codemirror/legacy-modes/mode/clike'

const props = defineProps({
    modelValue: {
        type: String,
        default: ''
    }
})

const emit = defineEmits(['update:modelValue'])
const editorRef = ref(null)
let editorView = null

onMounted(() => {
    const state = EditorState.create({
        doc: props.modelValue,
        extensions: [
            keymap.of(defaultKeymap),
            oneDark,
            lintGutter(),
            // âœ… Use Dart Language here
            StreamLanguage.define(dart),
            
            EditorView.updateListener.of(update => {
                if (update.docChanged) {
                    const value = update.state.doc.toString()
                    emit('update:modelValue', value)
                }
            })
        ]
    })

    editorView = new EditorView({
        state,
        parent: editorRef.value
    })
})

watch(() => props.modelValue, (newVal) => {
    if (!editorView) return
    const current = editorView.state.doc.toString()
    if (newVal !== current) {
        editorView.dispatch({
            changes: { from: 0, to: current.length, insert: newVal }
        })
    }
})

const sendToBackend = async () => {
    if (!editorView) return
    const code = editorView.state.doc.toString()
       try {
        const res = await $fetch('/api/run-code', {
            method: 'POST',
            body: { code, language: 'dart' }
        })
        console.log('Backend Response:', res)
        alert('Code sent successfully!')
    } catch (err) {
        console.error('Error sending code:', err)
        alert('Error sending code')
    }
}
</script>

<style scoped>
.editor-wrapper {
    display: flex;
    flex-direction: column;
}

.editor {
    height: 400px;
    border: 1px solid #333;
    border-radius: 6px;
    overflow: hidden;
}
</style>