// /composables/useCodeMirror.js
import { ref, onMounted } from "vue";
import { EditorState } from "@codemirror/state";
import {
  EditorView,
  lineNumbers,
  highlightSpecialChars,
  drawSelection,
  highlightActiveLine,
  keymap
} from "@codemirror/view";
import { StreamLanguage } from "@codemirror/language";
import { dart } from "@codemirror/legacy-modes/mode/clike";
import { oneDark } from "@codemirror/theme-one-dark";
import { lintGutter } from "@codemirror/lint"; // Note: 'linter' is not needed here anymore
import { history, defaultKeymap, historyKeymap, indentWithTab } from "@codemirror/commands";

// Import your comprehensive linter (which is already an Extension)
import { dartExtendedLinter } from '../utils/dartLinter.js';

export function useCodeMirror(initialCode = "") {
  const editorContainer = ref(null);
  const editorView = ref(null);
  const uploadedFileName = ref("");

  const initEditor = () => {
    if (editorContainer.value && !editorView.value) {
      editorView.value = new EditorView({
        state: EditorState.create({
          doc: initialCode,
          extensions: [
            lineNumbers(),
            highlightSpecialChars(),
            history(),
            drawSelection(),
            EditorState.allowMultipleSelections.of(true),
            highlightActiveLine(),
            keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
            
            // Dart Syntax Highlighting
            StreamLanguage.define(dart),
            
            oneDark,
            lintGutter(), // The red dots on the left side
            
            // ✅ CORRECT: Pass the extension directly
            dartExtendedLinter, 
          ],
        }),
        parent: editorContainer.value,
      });
    }
  };

  const focusEditor = () => {
    if (editorView.value) editorView.value.focus();
  };

  const handleFileUpload = (event) => {
    const file = event.target.files[0];
    if (!file) return;

    uploadedFileName.value = file.name;

    const reader = new FileReader();
    reader.onload = (e) => {
      const fileContent = e.target.result;
      if (editorView.value) {
        editorView.value.dispatch({
          changes: {
            from: 0,
            to: editorView.value.state.doc.length,
            insert: fileContent,
          },
        });
      }
    };
    reader.readAsText(file);
  };

  const getCode = () =>
    editorView.value ? editorView.value.state.doc.toString() : "";

  onMounted(() => {
    initEditor();
  });

  return {
    editorContainer,
    editorView,
    uploadedFileName,
    focusEditor,
    handleFileUpload,
    getCode,
    initEditor,
  };
}