// /composables/useCodeMirror.js
import { ref, onMounted, onBeforeUnmount } from "vue";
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
  const code = ref(initialCode);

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
            EditorView.updateListener.of((update) => {
              if (update.docChanged) {
                code.value = update.state.doc.toString();
              }
            }),
            
            // Dart Syntax Highlighting
            StreamLanguage.define(dart),
            
            oneDark,
            lintGutter(), // The red dots on the left side
            
            // Pass the linter extension directly.
            dartExtendedLinter, 
          ],
        }),
        parent: editorContainer.value,
      });
      editorContainer.value.cmView = editorView.value;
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
        setCode(fileContent);
      }
    };
    reader.readAsText(file);
  };

  const getCode = () =>
    editorView.value ? editorView.value.state.doc.toString() : code.value;

  const setCode = (nextCode = "") => {
    code.value = nextCode;

    if (!editorView.value) return;

    editorView.value.dispatch({
      changes: {
        from: 0,
        to: editorView.value.state.doc.length,
        insert: nextCode,
      },
    });
  };

  onMounted(() => {
    initEditor();
  });

  onBeforeUnmount(() => {
    if (editorView.value) {
      editorView.value.destroy();
      editorView.value = null;
    }
    if (editorContainer.value?.cmView) {
      delete editorContainer.value.cmView;
    }
  });

  return {
    editorContainer,
    editorView,
    uploadedFileName,
    code,
    focusEditor,
    handleFileUpload,
    getCode,
    setCode,
    initEditor,
  };
}
