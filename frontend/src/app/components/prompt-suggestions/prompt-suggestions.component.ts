import { Component, EventEmitter, Input, Output } from '@angular/core';
import { CommonModule } from '@angular/common';

@Component({
  selector: 'app-prompt-suggestions',
  imports: [CommonModule],
  templateUrl: './prompt-suggestions.component.html',
  styleUrl: './prompt-suggestions.component.scss',
  standalone: true
})

export class PromptSuggestionsComponent {
  @Input() isDisabled: boolean = false;

  @Output() suggestionClick = new EventEmitter<string>();

  prompts: string[] = [
    "Wie ist der aktuelle Live-Status von Maschine DEMA1028?",
    "Zeige mir die durchschnittlichen OEE der letzten Woche incl. den Maschinen.",
    "Welche Alarme haben gestern am längsten gedauert?"
  ];

  selectPrompt(prompt: string) {
    if (!this.isDisabled) {
      this.suggestionClick.emit(prompt);
    }
  }
}
