import 'package:dart_pdf_tabs/dart_pdf_tabs.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MaterialApp(home: TabsExample()));

/// Whatever your app keeps per tab. Only a title is needed.
class Note with DocumentTabEntry {
  Note(this.title, {this.edited = false});

  @override
  final String title;
  final bool edited;
}

class TabsExample extends StatefulWidget {
  const TabsExample({super.key});

  @override
  State<TabsExample> createState() => _TabsExampleState();
}

class _TabsExampleState extends State<TabsExample> {
  final _tabs = DocumentTabs<Note>()
    ..add(Note('Site plan.pdf'))
    ..add(Note('Lease agreement (signed).pdf', edited: true))
    ..add(Note('Invoice 1042.pdf'));
  final _strip = DocumentTabStripController();
  int _created = 0;

  void _add() => _tabs.add(Note('Untitled ${++_created}.pdf'));

  void _close(int index) {
    // Keeps the next close button under the pointer, as browsers do.
    _strip.holdWidthForClose();
    _tabs.remove([_tabs[index]]);
  }

  /// The searchable grid of every open tab.
  Future<void> _showAll() => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: ListenableBuilder(
            listenable: _tabs,
            builder: (context, _) => DocumentTabsOverview<Note>(
              tabs: _tabs.tabs,
              activeIndex: _tabs.activeIndex,
              titleOf: (note) => note.title,
              onActivate: (index) {
                _tabs.activate(index);
                Navigator.pop(context);
              },
              onCloseTabs: (notes) async => _tabs.remove(notes),
              tileBuilder: (context, index, selection) => DocumentTabTile(
                title: _tabs[index].title,
                isDirty: _tabs[index].edited,
                selected: index == _tabs.activeIndex,
                selection: selection,
                onTap: () {
                  _tabs.activate(index);
                  Navigator.pop(context);
                },
                onClose: () => _tabs.remove([_tabs[index]]),
              ),
            ),
          ),
        ),
      );

  @override
  void dispose() {
    _tabs.dispose();
    _strip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: _tabs,
            builder: (context, _) => Column(
              children: [
                DocumentTabStrip<Note>(
                  tabs: _tabs.tabs,
                  activeIndex: _tabs.activeIndex,
                  controller: _strip,
                  titleOf: (note) => note.title,
                  isDirtyOf: (note) => note.edited,
                  onActivate: _tabs.activate,
                  onClose: _close,
                  onReorder: _tabs.reorder,
                  onAdd: _add,
                  onShowAll: _showAll,
                ),
                Expanded(
                  child: Center(
                    child: Text(_tabs.tabs.isEmpty
                        ? 'No open tabs'
                        : _tabs[_tabs.activeIndex].title),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
